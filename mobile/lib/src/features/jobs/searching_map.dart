import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../widgets/kazi_map.dart';

/// The map a customer watches while KAZI looks for someone to do their job.
///
/// Replaces the old bare "Waiting for bids" screen. That screen collapsed to
/// nothing whenever no worker had been matched yet, which is exactly the moment
/// the customer most needs to see that something is happening — so this one
/// always draws the map, runs the radar while the search is live, and reports
/// how many workers have been reached and how many have answered.
class SearchingMap extends StatelessWidget {
  const SearchingMap({
    super.key,
    required this.home,
    required this.workers,
    required this.searching,
    required this.invited,
    required this.bidCount,
    required this.elapsedSeconds,
    required this.lang,
    this.focusedWorkerId,
    this.onWorkerTap,
  });

  final LatLng home;
  final List<Worker> workers;
  final bool searching;
  final int invited;
  final int bidCount;
  final int elapsedSeconds;
  final Lang lang;
  final String? focusedWorkerId;
  final void Function(Worker worker)? onWorkerTap;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(KaziRadius.card),
          child: Stack(
            children: [
              KaziMap(
                home: home,
                workers: workers,
                searching: searching,
                radiusMeters: 2600,
                height: 290,
                focusedWorkerId: focusedWorkerId,
                onWorkerTap: onWorkerTap,
              ),
              Positioned(
                left: 12,
                right: 12,
                top: 12,
                child: _StatusStrip(
                  searching: searching,
                  workersOnMap: workers.length,
                  lang: lang,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            // Someone who found the job on the board and bid was reached too,
            // even without an invitation — "0 reached, 1 offer" read as a bug.
            _Stat(
              value: '${invited > bidCount ? invited : bidCount}',
              label: const TP('reached', 'wamefikiwa')(lang),
            ),
            _Stat(
              value: '$bidCount',
              label: bidCount == 1
                  ? const TP('offer back', 'bei imefika')(lang)
                  : const TP('offers back', 'bei zimefika')(lang),
            ),
            _Stat(
              value: _elapsed(elapsedSeconds),
              label: const TP('searching', 'inatafuta')(lang),
            ),
          ],
        ),
        if (searching) ...[
          const SizedBox(height: 10),
          Text(
            bidCount > 0
                ? TP(
                    '$bidCount ${bidCount == 1 ? 'offer' : 'offers'} so far. '
                        'More can arrive while the job stays open.',
                    'Bei $bidCount hadi sasa. Nyingine zinaweza kufika kazi '
                        'ikiwa wazi.',
                  )(lang)
                : invited == 0
                ? const TP(
                    'Nobody nearby offers this job right now. We keep looking '
                        'as workers come free — or cancel and try another '
                        'service.',
                    'Hakuna mtu wa karibu anayefanya kazi hii kwa sasa. '
                        'Tunaendelea kutafuta wanapopatikana — au ghairi na '
                        'ujaribu huduma nyingine.',
                  )(lang)
                : TP(
                    'Sent to $invited nearby ${invited == 1 ? 'worker' : 'workers'}. '
                        'You can accept an offer as soon as one arrives.',
                    'Imetumwa kwa wafanyakazi $invited wa karibu. '
                        'Unaweza kukubali bei mara itakapofika.',
                  )(lang),
            style: sans(13, weight: 500, color: c.ink2, height: 1.45),
          ),
        ],
      ],
    );
  }

  static String _elapsed(int seconds) {
    if (seconds < 60) return '${seconds}s';
    final minutes = seconds ~/ 60;
    if (minutes < 60) return '${minutes}m';
    return '${minutes ~/ 60}h';
  }
}

/// Floating strip over the map: a live dot plus what is happening right now.
class _StatusStrip extends StatelessWidget {
  const _StatusStrip({
    required this.searching,
    required this.workersOnMap,
    required this.lang,
  });

  final bool searching;
  final int workersOnMap;
  final Lang lang;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    // Everyone online, of any skill — not the people this job was sent to,
    // which the "reached" figure below counts.
    final text = !searching
        ? const TP('Search finished', 'Utafutaji umekamilika')(lang)
        : workersOnMap == 0
        ? const TP('No one available yet', 'Hakuna mtu bado')(lang)
        : TP(
            '$workersOnMap ${workersOnMap == 1 ? 'worker' : 'workers'} online nearby',
            'Wafanyakazi $workersOnMap wako karibu mtandaoni',
          )(lang);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(KaziRadius.pill),
        border: Border.all(color: c.line),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          if (searching)
            _LiveDot(color: c.brand)
          else
            Icon(Icons.check_rounded, size: 15, color: c.success),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: sans(13, weight: 700, color: c.ink),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// Small pulsing dot — the cheapest honest signal that polling is still live.
class _LiveDot extends StatefulWidget {
  const _LiveDot({required this.color});
  final Color color;

  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: widget.color.withValues(alpha: 0.35 + 0.65 * _c.value),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(KaziRadius.field),
          border: Border.all(color: c.line),
          boxShadow: context.kaziShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: display(19, weight: 700, color: c.ink)),
            const SizedBox(height: 2),
            Text(label, style: sans(11.5, weight: 600, color: c.ink3)),
          ],
        ),
      ),
    );
  }
}
