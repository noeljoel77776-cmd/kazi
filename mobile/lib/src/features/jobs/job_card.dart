import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/service_icons.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

/// Human label and colour for each job status.
///
/// [asWorker] words it for the person doing the job: "Worker selected" is
/// news to a customer, but to the worker it is "you accepted, go".
({String label, PillTone tone}) statusDisplay(
  String status,
  Lang lang, {
  bool asWorker = false,
}) {
  const forWorker = {
    'worker_selected': TP(
      'Accepted — start the trip',
      'Umekubali — anza safari',
    ),
    'worker_en_route': TP('Heading there', 'Unaelekea'),
    'arrived': TP("You're there", 'Umefika'),
  };
  const labels = {
    'draft': TP('Draft', 'Rasimu'),
    'requested': TP('Requested', 'Imeombwa'),
    'matching': TP('Finding workers', 'Kutafuta wafanyakazi'),
    'bidding': TP('Taking bids', 'Inapokea bei'),
    'worker_selected': TP('Worker selected', 'Mfanyakazi amechaguliwa'),
    'worker_en_route': TP('On the way', 'Njiani'),
    'arrived': TP('Arrived', 'Amefika'),
    'in_progress': TP('In progress', 'Inaendelea'),
    'completed': TP('Completed', 'Imekamilika'),
    'payment_pending': TP('Awaiting payment', 'Inasubiri malipo'),
    'paid': TP('Paid', 'Imelipwa'),
    'disputed': TP('Disputed', 'Kuna mgogoro'),
    'cancelled': TP('Cancelled', 'Imesitishwa'),
  };
  final tone = switch (status) {
    'paid' || 'completed' => PillTone.success,
    'cancelled' || 'disputed' => PillTone.danger,
    'bidding' || 'matching' => PillTone.accent,
    _ => PillTone.brand,
  };
  final label =
      (asWorker ? forWorker[status] : null) ??
      labels[status] ??
      TP(status, status);
  return (label: label(lang), tone: tone);
}

/// The five states a customer follows on the tracking timeline, in order.
const trackedStatuses = [
  'worker_selected',
  'worker_en_route',
  'arrived',
  'in_progress',
  'completed',
];

class JobCard extends ConsumerWidget {
  const JobCard({super.key, required this.job});
  final Job job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final me = ref.watch(sessionProvider).user?.id;
    final asWorker = me != null && job.worker?.userId == me;
    // Late outranks the stage: "On the way" is not true any more if it is
    // well past when they should have been there.
    final status = job.late
        ? (
            label: const TP('Running late', 'Amechelewa')(lang),
            tone: PillTone.danger,
          )
        : statusDisplay(job.status, lang, asWorker: asWorker);
    final price = job.agreedPrice != null
        ? tsh(job.agreedPrice!)
        : '${tsh(job.budgetMin)}–${amountOnly(job.budgetMax)}';
    final done = {'paid', 'completed', 'cancelled'}.contains(job.status);

    return KaziCard(
      onTap: () => context.push('/jobs/${job.id}'),
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // What kind of work, at a glance, before a word is read.
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: done ? c.surface2 : c.brandSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              serviceIcon(job.service.slug),
              size: 23,
              color: done ? c.ink3 : c.brand,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The title gets the whole width: sharing it with a price
                // range ("TSh 15,000–25,000") wrapped even short titles onto
                // two lines on a phone. The money moves to the status row.
                Text(
                  job.task,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: sans(
                    15.5,
                    weight: 800,
                    color: done ? c.ink2 : c.ink,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${job.service.name(lang == Lang.sw)} · ${job.address.line1}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: sans(12.5, weight: 600, color: c.ink3),
                ),
                if (job.groupPlacesLeft != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.groups_rounded, size: 15, color: c.brand),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          TP(
                            'Team · ${job.groupPlacesLeft} of ${job.groupPlaces ?? job.groupPlacesLeft} places left',
                            'Timu · nafasi ${job.groupPlacesLeft} kati ya ${job.groupPlaces ?? job.groupPlacesLeft} zimebaki',
                          )(lang),
                          style: sans(12.5, weight: 800, color: c.brand),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 6),
                // The price on its own line: a range like "TSh 25,000–40,000"
                // beside the status squeezed the progress line to "N…" on a
                // 411dp Android screen.
                Text(
                  price,
                  style: sans(14.5, weight: 800, color: done ? c.ink2 : c.ink)
                      .copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    KaziPill(status.label, tone: status.tone),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _Progress(job: job, asWorker: asWorker),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The one line that says what is happening now: who is coming and when,
/// how many offers, how far — whichever this job's moment is about.
class _Progress extends ConsumerWidget {
  const _Progress({required this.job, required this.asWorker});
  final Job job;
  final bool asWorker;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);

    Widget line(IconData icon, String text, {Color? color}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color ?? c.ink3),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: sans(12.5, weight: 700, color: color ?? c.ink2),
          ),
        ),
      ],
    );

    // On the job board, distance is what a worker decides by.
    if (job.distanceKm != null) {
      return line(
        Icons.near_me_rounded,
        TP(
          '${job.distanceKm!.toStringAsFixed(1)} km away',
          'km ${job.distanceKm!.toStringAsFixed(1)} kutoka hapa',
        )(lang),
        color: c.brand,
      );
    }
    if (job.arriveBy != null) {
      final at = timeOfDay(job.arriveBy!.toLocal());
      if (job.late) {
        return line(
          Icons.warning_amber_rounded,
          TP('Was due $at', 'Alitakiwa $at')(lang),
          color: c.danger,
        );
      }
      final who = asWorker ? null : job.worker?.name.split(' ').first;
      return line(
        Icons.schedule_rounded,
        who == null
            ? TP('Be there by $at', 'Fika kabla ya $at')(lang)
            : TP('$who · by $at', '$who · kabla ya $at')(lang),
        color: c.brand,
      );
    }
    return switch (job.status) {
      'matching' => line(
        Icons.radar_rounded,
        const TP('Finding a worker nearby', 'Tunatafuta mfanyakazi')(lang),
      ),
      'bidding' => line(
        Icons.local_offer_outlined,
        job.bidCount == 0
            ? const TP('No offers yet', 'Bado hakuna bei')(lang)
            : TP(
                '${job.bidCount} ${job.bidCount == 1 ? 'offer' : 'offers'}',
                'Bei ${job.bidCount}',
              )(lang),
        color: job.bidCount > 0 ? c.brand : null,
      ),
      'arrived' || 'in_progress' when job.worker != null => line(
        Icons.person_rounded,
        asWorker
            ? job.customerName.split(' ').first
            : job.worker!.name.split(' ').first,
      ),
      _ => line(Icons.event_rounded, shortDate(job.scheduledFor.toLocal())),
    };
  }
}


/// Jobs as a list to show: each team request's places folded into one entry
/// (the list of its jobs), every other job on its own.
List<Object> foldTeams(List<Job> jobs) {
  final out = <Object>[];
  final teams = <String, List<Job>>{};
  for (final j in jobs) {
    final g = j.groupId;
    if (g == null) {
      out.add(j);
    } else if (teams.containsKey(g)) {
      teams[g]!.add(j);
    } else {
      teams[g] = [j];
      out.add(teams[g]!);
    }
  }
  return out;
}

/// A customer's team request in their list: how many people are hired.
class TeamCard extends ConsumerWidget {
  const TeamCard({super.key, required this.jobs});

  /// The request's places in this list (all share a group id).
  final List<Job> jobs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final first = jobs.first;
    final hired = jobs.where((j) => !{'bidding', 'matching', 'cancelled'}.contains(j.status)).length;
    final places = jobs.length;
    return KaziCard(
      onTap: () => context.push('/team-requests/${first.groupId}'),
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(color: c.brandSoft, borderRadius: BorderRadius.circular(14)),
            child: Icon(Icons.groups_rounded, size: 24, color: c.brand),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  first.groupTitle ?? first.task,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: sans(15.5, weight: 800, color: c.ink, height: 1.3),
                ),
                const SizedBox(height: 4),
                Text(
                  TP('Team request · ${first.address.line1}', 'Ombi la timu · ${first.address.line1}')(lang),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: sans(12.5, weight: 600, color: c.ink3),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: places == 0 ? 0 : hired / places,
                          minHeight: 6,
                          backgroundColor: c.surface2,
                          color: c.brand,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      TP('$hired of $places hired', '$hired kati ya $places')(lang),
                      style: sans(12.5, weight: 800, color: c.ink2),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(Icons.chevron_right_rounded, color: c.ink3),
        ],
      ),
    );
  }
}
