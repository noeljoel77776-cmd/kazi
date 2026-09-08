import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

const _verificationLabel = {
  'account_verified': TP('Account verified', 'Akaunti imethibitishwa'),
  'identity_verified': TP('ID verified', 'ID imethibitishwa'),
  'skill_verified': TP('Skill verified', 'Ujuzi umethibitishwa'),
  'trusted_worker': TP('Trusted worker', 'Mfanyakazi wa kuaminika'),
};

/// Worker card.
///
/// Header band with the person, a divider, their headline in prose, then a 2×2
/// grid of the facts a customer decides on — availability, experience, distance
/// and price — and one full-width action. Matches the web card exactly.
///
/// [featured] marks the top-ranked match: tinted header and a solid button, so
/// the recommendation reads at a glance.
class WorkerRow extends ConsumerWidget {
  const WorkerRow({
    super.key,
    required this.worker,
    this.featured = false,
    this.actionLabel,
    this.onAction,
  });

  final Worker worker;
  final bool featured;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final available = worker.availability == 'available';

    // Four states, not two. "Active now" is a claim about this moment and is
    // only made when the worker has actually been heard from; "Available" is
    // the switch they left on. Saying the first when you mean the second is
    // how a customer ends up waiting on someone who went home.
    final availability = switch (worker.presence) {
      'active' => const TP('Active now', 'Yupo mtandaoni')(lang),
      'on_a_job' => const TP('On another job', 'Ana kazi nyingine')(lang),
      'available' => const TP('Available', 'Anapatikana')(lang),
      _ => const TP('Offline', 'Hayupo')(lang),
    };

    final price = worker.quotedPrice ??
        (worker.priceItems.isNotEmpty ? worker.priceItems.first.amount : null);

    final label = actionLabel ?? const TP('View profile', 'Angalia wasifu')(lang);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: featured ? c.brand : c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header band
          Container(
            color: featured ? c.brandSoft : c.surface,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: featured ? c.brand : c.surface2,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    worker.initials,
                    style: display(15, weight: 800, color: featured ? c.brandInk : c.ink2),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              worker.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: sans(15.5, weight: 700, color: c.ink),
                            ),
                          ),
                          if (worker.isVerified) ...[
                            const SizedBox(width: 6),
                            const VerifiedBadge(size: 14),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        worker.headline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sans(12.5, weight: 500, color: c.ink2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: c.accentSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.star_rounded, size: 13, color: c.accent),
                      const SizedBox(width: 3),
                      Text(
                        worker.rating.toStringAsFixed(2),
                        style: sans(11.5, weight: 700, color: c.accentInk),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          Divider(height: 1, thickness: 1, color: c.line),

          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  worker.bio ??
                      TP(
                        '${worker.headline} across Dar es Salaam.',
                        '${worker.headline} kote Dar es Salaam.',
                      )(lang),
                  style: sans(13.5, color: c.ink2, height: 1.55),
                ),
                const SizedBox(height: 14),

                // 2×2 fact grid
                Row(
                  children: [
                    Expanded(
                      child: _Fact(
                        // A live dot for someone actually here, a plain tick
                        // for a switch left on, a briefcase for busy.
                        icon: switch (worker.presence) {
                          'active' => Icons.circle,
                          'on_a_job' => Icons.work_history_outlined,
                          'available' => Icons.check_circle_outline_rounded,
                          _ => Icons.circle_outlined,
                        },
                        iconColor: switch (worker.presence) {
                          'active' => c.success,
                          'on_a_job' => c.accentInk,
                          _ => null,
                        },
                        iconSize: worker.presence == 'active' ? 9 : null,
                        value: availability,
                        color: available ? c.success : c.ink3,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _Fact(
                        icon: Icons.work_outline_rounded,
                        value: '${worker.completedJobs} ${S.jobs(lang)}',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _Fact(
                        icon: Icons.location_on_outlined,
                        value: worker.distanceKm != null
                            ? '${worker.distanceKm!.toStringAsFixed(1)} km'
                                '${worker.etaMinutes != null ? ' · ${worker.etaMinutes} min' : ''}'
                            : 'Dar es Salaam',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _Fact(
                        icon: Icons.payments_outlined,
                        value: price != null
                            ? tsh(price)
                            : const TP('On request', 'Kwa ombi')(lang),
                      ),
                    ),
                  ],
                ),

                if (worker.verification != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    (_verificationLabel[worker.verification] ??
                        TP(worker.verification!, worker.verification!))(lang),
                    style: sans(11.5, weight: 700, color: c.brand),
                  ),
                ],

                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: featured
                      ? FilledButton(
                          onPressed: onAction ??
                              () => context.push('/workers/${worker.id}'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                            textStyle: sans(13.5, weight: 700),
                          ),
                          child: Text(label),
                        )
                      : OutlinedButton(
                          onPressed: onAction ??
                              () => context.push('/workers/${worker.id}'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: c.brand,
                            minimumSize: const Size.fromHeight(44),
                            side: BorderSide(color: c.brand, width: 1.5),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                            textStyle: sans(13.5, weight: 700),
                          ),
                          child: Text(label),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({
    required this.icon,
    required this.value,
    this.color,
    this.iconColor,
    this.iconSize,
  });

  final IconData icon;
  final String value;
  final Color? color;
  final Color? iconColor;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Row(
      children: [
        Icon(icon, size: iconSize ?? 16, color: iconColor ?? color ?? c.ink2),
        SizedBox(width: iconSize == null ? 7 : 7 + (16 - iconSize!) / 2),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: sans(12.5, weight: 600, color: c.ink),
          ),
        ),
      ],
    );
  }
}
