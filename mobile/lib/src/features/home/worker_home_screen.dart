import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../account/notifications_screen.dart';
import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/language_toggle.dart';
import '../../widgets/registration_status.dart';
import '../../widgets/skill_filter.dart';
import '../jobs/bid_card.dart';
import '../jobs/job_card.dart';
import '../jobs/messages_screen.dart';
import '../jobs/offer_card.dart';

/// A worker's home: am I online, is anyone asking for me, what work is near.
///
/// The customer home sells hiring — a search box, services, a list of workers.
/// None of that is a worker's question. Other workers are not shown here at
/// all (they are dots on the map tab); the screen is the work.
class WorkerHomeScreen extends ConsumerWidget {
  const WorkerHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final user = ref.watch(sessionProvider).user;
    final profile = ref.watch(myWorkerProfileProvider);
    final current = ref.watch(workerJobsProvider);
    final open = ref.watch(openJobsProvider);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator.adaptive(
          onRefresh: () async {
            ref.invalidate(myWorkerProfileProvider);
            ref.invalidate(workerJobsProvider);
            ref.invalidate(openJobsProvider);
            ref.invalidate(myOffersProvider);
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 32 + context.navClearance),
            children: [
              // The greeting, and the way into every conversation beside it.
              Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${S.hello(lang)}, ${user?.fullName.split(' ').first ?? ''}',
                        style: display(32, weight: 700, color: c.ink),
                      ),
                    ),
                  ),
                  const LanguageToggle(),
                  ChatIconButton(onPressed: () => context.push('/messages')),
                  const NotificationBellButton(),
                ],
              ),
              const SizedBox(height: 18),
              const SuspendedBanner(),
              const PendingBanner(),
              profile.when(
                loading: () => const LoadingBlock(height: 96),
                error: (e, _) => ErrorNote(
                  '$e',
                  onRetry: () => ref.invalidate(myWorkerProfileProvider),
                ),
                data: (w) =>
                    w == null ? const _SetUpCard() : _OnlineCard(worker: w),
              ),
              const SizedBox(height: 12),
              const _EarningsCard(),
              const SizedBox(height: 22),

              // A request outranks everything: it is gone in seconds.
              const OfferInbox(),
              const BidInbox(),

              current.when(
                loading: () => const SizedBox.shrink(),
                error: (_, __) => const SizedBox.shrink(),
                data: (jobs) => jobs.isEmpty
                    ? const SizedBox.shrink()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SectionHeader(
                            const TP('Your work now', 'Kazi yako sasa')(lang),
                          ),
                          for (final j in jobs)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: JobCard(job: j),
                            ),
                          const SizedBox(height: 14),
                        ],
                      ),
              ),

              SectionHeader(
                const TP('Jobs near you', 'Kazi karibu nawe')(lang),
              ),
              open.when(
                loading: () => const LoadingBlock(height: 120),
                error: (e, _) => profile.valueOrNull == null
                    ? const SizedBox.shrink()
                    : ErrorNote(
                        '$e',
                        onRetry: () => ref.invalidate(openJobsProvider),
                      ),
                data: (all) {
                  final jobs = filterBySkill(
                    all,
                    ref.watch(workSkillFilterProvider),
                  );
                  return Column(
                    children: [
                      SkillFilterBar(jobs: all),
                      if (all.isNotEmpty && jobs.isEmpty)
                        EmptyState(
                          const TP(
                            'No open jobs in this skill right now.',
                            'Hakuna kazi wazi ya ujuzi huu sasa hivi.',
                          )(lang),
                        )
                      else
                        jobs.isEmpty
                            ? EmptyState(
                                const TP(
                                  'No open jobs near you right now. Stay online — when someone nearby posts a job in your skills, it comes straight to you.',
                                  'Hakuna kazi wazi karibu nawe sasa hivi. Kaa mtandaoni — mtu wa karibu akituma kazi ya ujuzi wako, itakufikia moja kwa moja.',
                                )(lang),
                              )
                            : Column(
                                children: [
                                  for (final (i, j) in jobs.indexed)
                                    KaziReveal(
                                      index: i,
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 10,
                                        ),
                                        child: JobCard(job: j),
                                      ),
                                    ),
                                ],
                              ),
                    ],
                  );
                },
              ),

              // No "post a job" here: worker accounts take jobs, never post them.
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// Online or off, as one big switch: the state a worker most needs to know
/// and most often changes. Online means requests can reach them.
class _OnlineCard extends ConsumerStatefulWidget {
  const _OnlineCard({required this.worker});
  final Worker worker;

  @override
  ConsumerState<_OnlineCard> createState() => _OnlineCardState();
}

class _OnlineCardState extends ConsumerState<_OnlineCard> {
  bool _busy = false;
  String? _error;

  Future<void> _set(bool on) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiProvider).setAvailability(on ? 'available' : 'offline');
      HapticFeedback.mediumImpact();
      ref.invalidate(myWorkerProfileProvider);
      ref.invalidate(openJobsProvider);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final status = widget.worker.availability;
    final online = status == 'available';
    final onJob = status == 'busy';

    return Column(
      children: [
        AnimatedContainer(
          duration: context.motion(KaziMotion.base),
          curve: KaziMotion.standard,
          padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
          decoration: BoxDecoration(
            color: online ? context.brandFill : c.surface,
            borderRadius: BorderRadius.circular(KaziRadius.card),
            border: Border.all(color: online ? context.brandFill : c.line),
            boxShadow: context.kaziShadow,
          ),
          child: Row(
            children: [
              // A status glyph, not a bare dot: a lone white circle read as a
              // radio button waiting to be tapped.
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: online
                      ? Colors.white.withValues(alpha: 0.18)
                      : (onJob ? c.accent.withValues(alpha: 0.18) : c.surface2),
                ),
                child: Icon(
                  online
                      ? Icons.wifi_tethering_rounded
                      : (onJob
                            ? Icons.handyman_rounded
                            : Icons.wifi_tethering_off_rounded),
                  size: 21,
                  color: online ? Colors.white : (onJob ? c.ink : c.ink3),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      online
                          ? const TP("You're online", 'Uko mtandaoni')(lang)
                          : onJob
                          ? const TP("You're on a job", 'Uko kazini')(lang)
                          : const TP("You're offline", 'Uko nje ya mtandao')(
                              lang,
                            ),
                      style: display(
                        19,
                        weight: 700,
                        color: online ? Colors.white : c.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      online
                          ? const TP(
                              'Job requests near you come straight here.',
                              'Maombi ya kazi karibu nawe yanakuja hapa.',
                            )(lang)
                          : onJob
                          ? const TP(
                              'New requests pause until this one is done.',
                              'Maombi mapya yanasubiri hadi umalize hii.',
                            )(lang)
                          : const TP(
                              'Go online to get job requests.',
                              'Ingia mtandaoni upate maombi ya kazi.',
                            )(lang),
                      style: sans(
                        13,
                        weight: 600,
                        color: online
                            ? Colors.white.withValues(alpha: 0.88)
                            : c.ink2,
                      ),
                    ),
                  ],
                ),
              ),
              if (!onJob)
                Switch.adaptive(
                  key: const Key('online-switch'),
                  value: online,
                  activeTrackColor: Colors.white.withValues(alpha: 0.35),
                  activeThumbColor: Colors.white,
                  onChanged: _busy ? null : _set,
                ),
            ],
          ),
        ),
        if (_error != null) ErrorNote(_error!),
      ],
    );
  }
}

/// A worker account without a work profile: nothing can be offered until they
/// say what they do and where.
class _SetUpCard extends ConsumerWidget {
  const _SetUpCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    return KaziCard(
      onTap: () => context.push('/work'),
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Icon(Icons.handyman_rounded, color: c.brand, size: 26),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  const TP(
                    'Set up your work profile',
                    'Weka wasifu wako wa kazi',
                  )(lang),
                  style: sans(15.5, weight: 800, color: c.ink),
                ),
                const SizedBox(height: 3),
                Text(
                  const TP(
                    'Say what you do and where, then go online.',
                    'Sema unachofanya na wapi, kisha ingia mtandaoni.',
                  )(lang),
                  style: sans(13, color: c.ink2),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: c.ink3),
        ],
      ),
    );
  }
}

/// The week's money at a glance, one tap from the full earnings screen.
class _EarningsCard extends ConsumerWidget {
  const _EarningsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = ref.watch(earningsProvider).valueOrNull;
    if (e == null) return const SizedBox.shrink();
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    return KaziCard(
      key: const Key('earnings-card'),
      onTap: () => context.push('/earnings'),
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
      child: Row(
        children: [
          Icon(Icons.account_balance_wallet_outlined, color: c.brand),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  const TP('Earned this week', 'Mapato wiki hii')(lang),
                  style: sans(12.5, weight: 700, color: c.ink3),
                ),
                Text(
                  tsh(e.week),
                  style: display(20, weight: 800, color: c.ink),
                ),
              ],
            ),
          ),
          if (e.owed > 0)
            Text(
              TP('${tsh(e.owed)} owed', 'Unadai ${tsh(e.owed)}')(lang),
              style: sans(12.5, weight: 800, color: c.brand),
            ),
          Icon(Icons.chevron_right_rounded, color: c.ink3),
        ],
      ),
    );
  }
}
