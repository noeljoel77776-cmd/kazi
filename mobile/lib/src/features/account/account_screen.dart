import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/location.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/mobile_money.dart';
import 'avatar_picker.dart';

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final user = ref.watch(sessionProvider).user;
    final addresses =
        ref.watch(addressesProvider).valueOrNull ?? const <Address>[];
    final methods =
        ref.watch(paymentMethodsProvider).valueOrNull ??
        const <PaymentMethod>[];
    final location = ref.watch(customerLocationProvider);

    if (user == null) return const SizedBox.shrink();

    return Scaffold(
      body: SafeArea(
        // The tab bar is translucent and content scrolls under it; the
        // lists add its height to their own bottom padding instead.
        bottom: false,
        child: RefreshIndicator.adaptive(
          onRefresh: () async {
            ref.invalidate(addressesProvider);
            ref.invalidate(paymentMethodsProvider);
            ref.invalidate(unreadNotificationsProvider);
            ref.invalidate(customerLocationProvider);
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 40 + context.navClearance),
            children: [
              // Profile header — the person, not a form. A worker's card also
              // carries what customers judge them by, and the way to change it.
              _ProfileCard(user: user, lang: lang),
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
                      label: const TP(
                        'Location unavailable',
                        'Eneo halipatikani',
                      )(lang),
                      tone: c.danger,
                      last: true,
                    ),
                    data: (resolved) => SettingsRow(
                      icon: resolved.isDevice
                          ? Icons.my_location_rounded
                          : Icons.location_on_outlined,
                      label: switch (resolved.source) {
                        LocationSource.device => const TP(
                          'Using your phone',
                          'Inatumia simu yako',
                        )(lang),
                        LocationSource.savedAddress => const TP(
                          'Using a saved address',
                          'Inatumia anwani',
                        )(lang),
                        LocationSource.fallback => const TP(
                          'Using Dar es Salaam',
                          'Inatumia Dar es Salaam',
                        )(lang),
                      },
                      value:
                          // The place by name, as everywhere else in the app;
                          // coordinates only until the name arrives.
                          ref.watch(currentPlaceProvider).valueOrNull?.label ??
                          '${resolved.coords.lat.toStringAsFixed(4)}, ${resolved.coords.lng.toStringAsFixed(4)}',
                      trailing: TextButton(
                        onPressed: () =>
                            ref.invalidate(customerLocationProvider),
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
                        Text(
                          S.language(lang),
                          style: sans(13, weight: 700, color: c.ink2),
                        ),
                        const SizedBox(height: 10),
                        KaziSegmented<Lang>(
                          options: const [
                            (Lang.en, 'English'),
                            (Lang.sw, 'Kiswahili'),
                          ],
                          selected: lang,
                          onChanged: (next) => persistLang(ref, next),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          S.appearance(lang),
                          style: sans(13, weight: 700, color: c.ink2),
                        ),
                        const SizedBox(height: 10),
                        KaziSegmented<ThemeMode>(
                          options: [
                            (
                              ThemeMode.light,
                              const TP('Light', 'Mwanga')(lang),
                            ),
                            (ThemeMode.dark, const TP('Dark', 'Giza')(lang)),
                            (
                              ThemeMode.system,
                              const TP('Auto', 'Otomatiki')(lang),
                            ),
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
              // Workers reach their profile from the card above.
              if (!user.isWorker) ...[
                SettingsGroup(
                  title: const TP('Working', 'Kufanya kazi')(lang),
                  children: [
                    Consumer(
                      builder: (_, r, __) {
                        final me = r.watch(myWorkerProfileProvider).valueOrNull;
                        return SettingsRow(
                          icon: Icons.handyman_outlined,
                          label: me == null
                              ? const TP('Work on KAZI', 'Fanya kazi KAZI')(
                                  lang,
                                )
                              : const TP('Your work profile', 'Wasifu wa kazi')(
                                  lang,
                                ),
                          value: me == null
                              ? const TP(
                                  'Offer your skills and get paid. A worker '
                                      'account takes jobs and cannot post them.',
                                  'Toa ujuzi wako upate malipo. Akaunti ya fundi '
                                      'hupokea kazi na haiwezi kutuma kazi.',
                                )(lang)
                              : me.skills
                                    .map((s) => s.name(lang == Lang.sw))
                                    .join(' · '),
                          onTap: () => context.push('/work'),
                          last: true,
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 22),
              ],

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
                  // Per job, or a monthly plan (KAZI Plus / KAZI Pro).
                  if (!user.isStaff)
                    Consumer(
                      builder: (_, r, __) {
                        final b = r.watch(billingProvider).valueOrNull;
                        return SettingsRow(
                          icon: Icons.workspace_premium_outlined,
                          label: const TP('Plan & fees', 'Mpango na ada')(lang),
                          value: b == null
                              ? null
                              : b.subscribed
                              ? b.current!.name
                              : const TP('Pay per job', 'Lipa kwa kila kazi')(
                                  lang,
                                ),
                          onTap: () => context.push('/plan'),
                        );
                      },
                    ),
                  // What they have spent, and anything still to pay. Hiring
                  // is the customer's side; a worker's money is Earnings.
                  if (!user.isWorker)
                    Consumer(
                      builder: (_, r, __) {
                        final s = r.watch(spendingProvider).valueOrNull;
                        final due = s?.toPayTotal ?? 0;
                        return SettingsRow(
                          icon: Icons.receipt_long_rounded,
                          label: const TP('Your spending', 'Matumizi yako')(
                            lang,
                          ),
                          value: s == null
                              ? null
                              : due > 0
                              ? TP(
                                  '${tsh(due)} to pay',
                                  '${tsh(due)} ya kulipa',
                                )(lang)
                              : TP(
                                  '${tsh(s.total)} spent',
                                  '${tsh(s.total)} zimetumika',
                                )(lang),
                          tone: due > 0 ? context.kazi.accentInk : null,
                          onTap: () => context.push('/spending'),
                        );
                      },
                    ),
                  for (final m in methods)
                    SettingsRow(
                      icon: Icons.smartphone_rounded,
                      label: m.label,
                      value: m.maskedRef,
                      trailing: m.isDefault
                          ? KaziPill(S.defaultLabel(lang))
                          : null,
                      onTap: () => showMobileMoneyActions(context, ref, m),
                    ),
                  SettingsRow(
                    icon: Icons.add_rounded,
                    label: const TP('Add mobile money', 'Ongeza pesa ya simu')(
                      lang,
                    ),
                    onTap: () => showAddMobileMoney(context),
                    last: true,
                  ),
                ],
              ),

              const SizedBox(height: 22),
              // One row to the full list, with what is new on it — five
              // untappable rows here made the page endless and said nothing
              // about what had been read.
              SettingsGroup(
                children: [
                  Consumer(
                    builder: (_, r, __) {
                      final unread =
                          r.watch(unreadNotificationsProvider).valueOrNull ?? 0;
                      return SettingsRow(
                        icon: Icons.notifications_none_rounded,
                        label: S.notifications(lang),
                        value: unread > 0
                            ? TP('$unread new', '$unread mpya')(lang)
                            : const TP('All caught up', 'Hakuna jipya')(lang),
                        trailing: unread > 0
                            ? Badge(label: Text(unread > 9 ? '9+' : '$unread'))
                            : null,
                        onTap: () {
                          r.invalidate(notificationsProvider);
                          context.push('/notifications');
                        },
                        last: true,
                      );
                    },
                  ),
                ],
              ),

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
  Future<void> _addAddress(
    BuildContext context,
    WidgetRef ref,
    bool makeDefault,
  ) async {
    final lang = ref.read(langProvider);
    final label = TextEditingController(text: 'Home');
    final line1 = TextEditingController();

    final saved = await showModalBottomSheet<bool>(
      // Over the whole app, so the tab bar never covers it.
      useRootNavigator: true,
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
              hintText: const TP('Label, e.g. Home', 'Jina, mfano Nyumbani')(
                lang,
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: line1,
            decoration: const InputDecoration(
              hintText: 'Mikocheni B, Plot 412',
            ),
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
      await ref
          .read(apiProvider)
          .createAddress(
            label: label.text.trim(),
            line1: line1.text.trim(),
            lat: position.lat,
            lng: position.lng,
            isDefault: makeDefault,
          );
      ref.invalidate(addressesProvider);
    } on ApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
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
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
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

class _ProfileCard extends ConsumerWidget {
  const _ProfileCard({required this.user, required this.lang});
  final User user;
  final Lang lang;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final me = user.isWorker
        ? ref.watch(myWorkerProfileProvider).valueOrNull
        : null;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(KaziRadius.card),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AvatarPicker(user: user),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.fullName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: display(
                        22,
                        weight: 700,
                        color: c.ink,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      user.phone ??
                          const TP(
                            'No phone number yet',
                            'Bado hakuna namba ya simu',
                          )(lang),
                      style: sans(13.5, weight: 500, color: c.ink2),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (user.phoneVerified)
                          KaziPill(
                            S.phoneVerified(lang),
                            icon: Icons.check_rounded,
                          ),
                        if (me?.verification != null)
                          KaziPill(
                            const TP(
                              'Verified worker',
                              'Fundi aliyethibitishwa',
                            )(lang),
                            icon: Icons.verified_rounded,
                            tone: PillTone.success,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (me != null) ...[
            const SizedBox(height: 16),
            Divider(height: 1, color: c.line),
            const SizedBox(height: 14),
            Row(
              children: [
                _Stat(
                  value: me.ratingCount == 0
                      ? '—'
                      : me.rating.toStringAsFixed(1),
                  label: me.ratingCount == 0
                      ? const TP('No ratings yet', 'Bado hujapimwa')(lang)
                      : TP(
                          '${me.ratingCount} ratings',
                          'Tathmini ${me.ratingCount}',
                        )(lang),
                  icon: Icons.star_rounded,
                  iconColor: c.accent,
                ),
                _Stat(
                  value: '${me.completedJobs}',
                  label: const TP('jobs done', 'kazi zilizokamilika')(lang),
                ),
                _Stat(
                  value: '${(me.completionRate * 100).round()}%',
                  label: const TP('completion', 'ukamilishaji')(lang),
                ),
              ],
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () => context.push('/work'),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: Text(
                const TP('Manage work profile', 'Simamia wasifu wa kazi')(lang),
              ),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.value,
    required this.label,
    this.icon,
    this.iconColor,
  });
  final String value;
  final String label;
  final IconData? icon;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: iconColor ?? c.ink),
                const SizedBox(width: 3),
              ],
              Text(value, style: display(19, weight: 700, color: c.ink)),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: sans(11.5, weight: 600, color: c.ink3),
          ),
        ],
      ),
    );
  }
}
