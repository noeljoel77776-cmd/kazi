import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/location.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../jobs/job_card.dart';
import '../jobs/bid_card.dart';
import '../jobs/offer_card.dart';
import '../workers/worker_row.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final user = ref.watch(sessionProvider).user;
    final services = ref.watch(servicesProvider);
    final active = ref.watch(activeJobsProvider);
    final nearby = ref.watch(nearbyWorkersProvider);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(activeJobsProvider);
            ref.invalidate(nearbyWorkersProvider);
            ref.invalidate(addressesProvider);
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              Text(
                '${S.hello(lang)}, ${user?.fullName.split(' ').first ?? ''}',
                style: display(32, weight: 700, color: c.ink),
              ),
              const SizedBox(height: 6),
              const _LocationChip(),
              const SizedBox(height: 20),

              _SearchBar(onTap: () => context.push('/jobs/new')),
              const SizedBox(height: 24),

              // A live offer outranks everything else on this screen.
              const OfferInbox(),

              // Then any price of theirs still in play — a countered bid needs
              // an answer and had nowhere to surface before.
              const BidInbox(),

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
                          for (final (i, job) in jobs.indexed)
                            KaziReveal(
                              index: i,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: JobCard(job: job),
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
                data: (rows) => SizedBox(
                  // Tall enough for a two-line name *and* a price that wraps:
                  // "Furniture Assembly" over "kutoka TSh 15,000" is the worst
                  // case, and at 132 it overflowed by five pixels.
                  height: 152,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.zero,
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (_, i) => _ServiceTile(service: rows[i]),
                  ),
                ),
              ),
              const SizedBox(height: 28),

              SectionHeader(
                S.nearbyWorkers(lang),
                action: TextButton(
                  onPressed: () => context.go('/workers'),
                  child: Text(S.seeAll(lang), style: sans(13, weight: 700, color: c.brand)),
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
                        child: WorkerRow(worker: w),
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
            child: Text(S.searchHint(lang), style: sans(15.5, weight: 600, color: c.ink3)),
          ),
        ],
      ),
    );
  }
}

class _AssistBanner extends ConsumerWidget {
  const _AssistBanner({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        color: c.brand,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.auto_awesome_rounded, size: 12, color: Colors.white),
                  const SizedBox(width: 6),
                  Text(
                    S.kaziAssist(lang).toUpperCase(),
                    style: sans(10.5, weight: 800, color: Colors.white).copyWith(letterSpacing: 0.8),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(S.assistHeadline(lang), style: display(20, weight: 700, color: Colors.white)),
            const SizedBox(height: 6),
            Text(
              S.assistBody(lang),
              style: sans(13.5, color: Colors.white.withValues(alpha: 0.82), height: 1.5),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: c.brand,
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.add_rounded, size: 18),
                  const SizedBox(width: 8),
                  Text(S.postJob(lang), style: sans(14, weight: 700, color: c.brand)),
                ],
              ),
            ),
          ],
        ),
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
              child: Icon(_iconFor(service.slug), size: 21, color: c.brand),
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
              loading: () => '…',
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

/// Maps the catalogue slug to a Material icon so the mobile client stays
/// independent of the SVG paths the web app uses.
IconData _iconFor(String slug) => switch (slug) {
      'gardening' => Icons.grass_rounded,
      'cleaning' => Icons.cleaning_services_rounded,
      'carpentry' => Icons.handyman_rounded,
      'plumbing' => Icons.plumbing_rounded,
      'electrical' => Icons.electrical_services_rounded,
      'painting' => Icons.format_paint_rounded,
      'moving' => Icons.local_shipping_rounded,
      'furniture-assembly' => Icons.chair_rounded,
      'landscaping' => Icons.park_rounded,
      'construction-assistance' => Icons.construction_rounded,
      'appliance-repair' => Icons.kitchen_rounded,
      'car-washing' => Icons.local_car_wash_rounded,
      'handyman' => Icons.build_rounded,
      'general-labor' => Icons.groups_rounded,
      _ => Icons.more_horiz_rounded,
    };
