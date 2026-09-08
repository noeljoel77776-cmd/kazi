import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/kazi_map.dart';
import 'package:latlong2/latlong.dart';

/// What the customer watches while dispatch runs.
///
/// A ride-hailing app answers "is anything happening" with a map, not a
/// paragraph — you can see the driver, and the others around them. This does
/// the same: the pin is the job, every available worker who could take it is
/// on the map, and the one currently being asked is picked out while the
/// countdown runs. If they pass, the highlight moves to the next one.
class DispatchStatus extends ConsumerStatefulWidget {
  const DispatchStatus({super.key, required this.job});
  final Job job;

  String get jobId => job.id;

  @override
  ConsumerState<DispatchStatus> createState() => _DispatchStatusState();
}

class _DispatchStatusState extends ConsumerState<DispatchStatus> {
  Timer? _tick;
  int _left = 0;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _left = _left > 0 ? _left - 1 : 0);
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final offer = ref.watch(jobOfferProvider(widget.jobId)).valueOrNull;

    // Re-sync the countdown whenever the poll brings a fresher number.
    if (offer != null && (offer.secondsRemaining - _left).abs() > 2) {
      _left = offer.secondsRemaining;
    }

    final candidates =
        ref.watch(matchesProvider(widget.jobId)).valueOrNull ??
        const <Worker>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The map is the answer to "is anything happening". It renders even
        // before a worker has been picked, because an empty map with the radar
        // running still says the search is live.
        KaziMap(
          home: LatLng(widget.job.address.lat, widget.job.address.lng),
          workers: candidates,
          searching: true,
          radiusMeters: 2600,
          height: 290,
          focusedWorkerId: offer?.workerId,
        ),
        const SizedBox(height: 12),
        if (candidates.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              TP(
                '${candidates.length} nearby ${candidates.length == 1 ? 'worker' : 'workers'} '
                    'can do this. We ask them one at a time.',
                'Wafanyakazi ${candidates.length} wa karibu wanaweza. '
                    'Tunawauliza mmoja baada ya mwingine.',
              )(lang),
              style: sans(13, color: c.ink2, height: 1.45),
            ),
          ),
        KaziCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation(c.brand),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      offer != null
                          ? const TP(
                              'Finding you someone',
                              'Tunakutafutia mtu',
                            )(lang)
                          : const TP('Looking nearby', 'Tunatafuta karibu')(
                              lang,
                            ),
                      style: display(19, weight: 700, color: c.ink),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              if (offer == null)
                Text(
                  const TP(
                    'Checking who is available around you right now.',
                    'Tunaangalia nani yupo karibu nawe sasa hivi.',
                  )(lang),
                  style: sans(13.5, color: c.ink2, height: 1.6),
                )
              else ...[
                Row(
                  children: [
                    Avatar(
                      offer.workerName
                          .split(' ')
                          .take(2)
                          .map((p) => p.isEmpty ? '' : p[0])
                          .join(),
                      tone: true,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            offer.workerName,
                            style: sans(15, weight: 700, color: c.ink),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${offer.distanceKm.toStringAsFixed(1)} km · '
                            '${offer.etaMinutes} ${const TP('min away', 'dk mbali')(lang)} · '
                            '${tsh(offer.quotedPrice)}',
                            style: sans(12.5, weight: 600, color: c.ink2),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${_left}s',
                          style: display(22, weight: 800, color: c.brand),
                        ),
                        Text(
                          const TP('to answer', 'kujibu')(lang),
                          style: sans(10.5, weight: 600, color: c.ink3),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: (_left / 45).clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: c.surface2,
                    valueColor: AlwaysStoppedAnimation(c.brand),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  offer.rank > 0
                      ? TP(
                          'Asked ${offer.rank + 1} workers so far — we move on '
                              'automatically if someone cannot take it.',
                          'Tumeuliza wafanyakazi ${offer.rank + 1} — tunaendelea '
                              'kiotomatiki mtu asipoweza.',
                        )(lang)
                      : const TP(
                          'We asked the closest suitable worker first. If they '
                              'cannot take it, we move on automatically.',
                          'Tumemuuliza aliye karibu zaidi. Asipoweza, tunaendelea '
                              'kiotomatiki.',
                        )(lang),
                  style: sans(12.5, color: c.ink3, height: 1.5),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
