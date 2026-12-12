import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../account/notifications_screen.dart';
import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/location.dart';
import '../../core/service_icons.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../jobs/job_card.dart';
import '../jobs/bid_card.dart';
import '../jobs/offer_card.dart';
import '../../widgets/language_toggle.dart';
import '../../widgets/registration_status.dart';
import '../workers/worker_row.dart';
import 'worker_home_screen.dart';
import '../jobs/messages_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).user;
    // A worker's home is their work, not a page for hiring.
    if (user?.isWorker ?? false) return const WorkerHomeScreen();
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final services = ref.watch(servicesProvider);
    final active = ref.watch(activeJobsProvider);
    final nearby = ref.watch(nearbyWorkersProvider);

    return Scaffold(
      body: SafeArea(
        // The tab bar is translucent and content scrolls under it; the
        // lists add its height to their own bottom padding instead.
        bottom: false,
        child: RefreshIndicator.adaptive(
          onRefresh: () async {
            ref.invalidate(activeJobsProvider);
            ref.invalidate(nearbyWorkersProvider);
            ref.invalidate(addressesProvider);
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
                        style: display(30, weight: 700, color: c.ink),
                      ),
                    ),
                  ),
                  // Room between a long name and the switch: the two were
                  // touching on a phone-width screen.
                  const SizedBox(width: 12),
                  const LanguageToggle(),
                  ChatIconButton(onPressed: () => context.push('/messages')),
                  const NotificationBellButton(),
                ],
              ),
              const SizedBox(height: 6),
              const _LocationChip(),
              const SizedBox(height: 20),
              const SuspendedBanner(),
              const PendingBanner(),

              _SearchBar(onTap: () => context.push('/jobs/new')),
              const SizedBox(height: 24),

              // A live offer outranks everything else on this screen.
              const OfferInbox(),

              // Then any price of theirs still in play — a countered bid needs
              // an answer and had nowhere to surface before.
              const BidInbox(),

              // Finished work still to pay for: the worker is waiting on it.
              const _PaymentDue(),

              active.when(
                loading: () => const LoadingBlock(height: 90),
                // Not silent: swallowing this hid the customer's own jobs with
                // no way to notice or retry.
                error: (e, __) => ErrorNote(
                  '$e',
                  onRetry: () => ref.invalidate(activeJobsProvider),
                ),
                data: (jobs) => jobs.isEmpty
                    ? const SizedBox.shrink()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SectionHeader(S.activeJobs(lang)),
                          // A team request is one card, not one per person.
                          for (final (i, item) in foldTeams(jobs).indexed)
                            KaziReveal(
                              index: i,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: item is Job
                                    ? JobCard(job: item)
                                    : TeamCard(jobs: item as List<Job>),
                              ),
                            ),
                          const SizedBox(height: 12),
                        ],
                      ),
              ),

              _AssistBanner(onTap: () => context.push('/jobs/new')),
              const SizedBox(height: 24),

              SectionHeader(S.popularServices(lang)),
              services.when(
                loading: () => const LoadingBlock(height: 130),
                error: (e, __) => ErrorNote('$e'),
                // Tall enough for a two-line name *and* a price that wraps:
                // "Furniture Assembly" over "kutoka TSh 15,000" is the worst
                // case (about 135). It was 152, which left a hole under every
                // icon.
                //
                // Wider than the page's padding on purpose: the row scrolls
                // out to the screen edge, so the next card peeks in as a hint
                // there is more, instead of being sliced at the margin.
                data: (rows) => SizedBox(
                  height: 140,
                  child: LayoutBuilder(
                    builder: (context, box) => OverflowBox(
                      maxWidth: box.maxWidth + 40,
                      child: SizedBox(
                        width: box.maxWidth + 40,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          itemCount: rows.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 12),
                          itemBuilder: (_, i) => _ServiceTile(service: rows[i]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 28),

              SectionHeader(
                S.nearbyWorkers(lang),
                action: TextButton(
                  onPressed: () => context.go('/workers'),
                  child: Text(
                    S.seeAll(lang),
                    style: sans(13, weight: 700, color: c.brand),
                  ),
                ),
              ),
              nearby.when(
                loading: () => const LoadingBlock(),
                error: (e, __) => ErrorNote('$e'),
                data: (workers) => Column(
                  children: [
                    for (final w in workers.take(4))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: WorkerTile(worker: w),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchBar extends ConsumerWidget {
  const _SearchBar({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    return KaziCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 22, color: c.brand),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              S.searchHint(lang),
              style: sans(15.5, weight: 600, color: c.ink3),
            ),
          ),
        ],
      ),
    );
  }
}

/// The invitation to post a job: what KAZI Assist does, and one clear button.
class _AssistBanner extends ConsumerWidget {
  const _AssistBanner({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(KaziRadius.card + 4),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [context.brandFill, context.brandFillDeep],
        ),
        boxShadow: [
          BoxShadow(
            color: context.brandFillDeep.withValues(alpha: 0.28),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.auto_awesome_rounded,
                      size: 12,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      S.kaziAssist(lang).toUpperCase(),
                      style: sans(
                        10.5,
                        weight: 800,
                        color: Colors.white,
                      ).copyWith(letterSpacing: 0.8),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            S.assistHeadline(lang),
            style: display(
              21,
              weight: 700,
              color: Colors.white,
            ).copyWith(height: 1.2),
          ),
          const SizedBox(height: 6),
          Text(
            S.assistBody(lang),
            style: sans(
              13.5,
              color: Colors.white.withValues(alpha: 0.84),
              height: 1.5,
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('home-post-job'),
              onPressed: onTap,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: c.brand,
                minimumSize: const Size.fromHeight(52),
                shape: const StadiumBorder(),
                elevation: 0,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    S.postJob(lang),
                    style: sans(15.5, weight: 800, color: c.brand),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.arrow_forward_rounded, size: 19, color: c.brand),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.verified_user_outlined,
                size: 14,
                color: Colors.white.withValues(alpha: 0.78),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  const TP(
                    'Free to post · Only verified workers',
                    'Bure kutuma · Mafundi waliothibitishwa tu',
                  )(lang),
                  style: sans(
                    12.5,
                    weight: 600,
                    color: Colors.white.withValues(alpha: 0.78),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ServiceTile extends ConsumerWidget {
  const _ServiceTile({required this.service});
  final Service service;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);

    return SizedBox(
      width: 132,
      child: KaziCard(
        onTap: () => context.push('/workers?service=${service.slug}'),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.brandSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(serviceIcon(service.slug), size: 21, color: c.brand),
            ),
            const Spacer(),
            Text(
              service.name(lang == Lang.sw),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: sans(13, weight: 700, color: c.ink, height: 1.25),
            ),
            const SizedBox(height: 3),
            Text(
              '${const TP('from', 'kutoka')(lang)} ${tsh(service.basePrice)}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: sans(11, weight: 600, color: c.ink3, height: 1.3),
            ),
          ],
        ),
      ),
    );
  }
}

/// Where we are searching from, stated plainly under the greeting.
class _LocationChip extends ConsumerWidget {
  const _LocationChip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final place = ref.watch(currentPlaceProvider);
    final source = ref.watch(customerLocationProvider).valueOrNull?.source;

    return Row(
      children: [
        Icon(
          source == LocationSource.device
              ? Icons.my_location_rounded
              : Icons.location_on_outlined,
          size: 15,
          color: c.brand,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            place.when(
              loading: () => const TP(
                'Finding your location…',
                'Tunatafuta eneo lako…',
              )(ref.watch(langProvider)),
              error: (_, __) => 'Dar es Salaam',
              data: (p) => p.label,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: sans(13.5, weight: 600, color: c.ink2),
          ),
        ),
      ],
    );
  }
}

/// "You have TSh X to pay" — finished jobs waiting for this customer.
class _PaymentDue extends ConsumerWidget {
  const _PaymentDue();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(spendingProvider).valueOrNull;
    if (s == null || s.toPay.isEmpty) return const SizedBox.shrink();
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final one = s.toPay.length == 1 ? s.toPay.first : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Material(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(KaziRadius.card),
        child: InkWell(
          key: const Key('payment-due'),
          borderRadius: BorderRadius.circular(KaziRadius.card),
          onTap: () => one != null
              ? context.push('/jobs/${one.$1}')
              : context.push('/spending'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: c.accent.withValues(alpha: 0.25),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.payments_outlined, color: c.accentInk),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        TP(
                          '${tsh(s.toPayTotal)} to pay',
                          '${tsh(s.toPayTotal)} ya kulipa',
                        )(lang),
                        style: sans(15.5, weight: 800, color: c.accentInk),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        one != null
                            ? TP(
                                '${one.$2} is done — pay so the worker gets their money.',
                                '${one.$2} imekamilika — lipa ili fundi apate pesa yake.',
                              )(lang)
                            : TP(
                                '${s.toPay.length} finished jobs are waiting for payment.',
                                'Kazi ${s.toPay.length} zilizokamilika zinasubiri malipo.',
                              )(lang),
                        style: sans(13, color: c.accentInk, height: 1.35),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: c.accentInk),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
