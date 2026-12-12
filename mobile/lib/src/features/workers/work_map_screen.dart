import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/kazi_map.dart';
import '../../widgets/skill_filter.dart';

/// A worker's map: open jobs as priced pins, other workers as plain dots.
///
/// Takes the place of the workers list for someone who works rather than
/// hires. Seeing where other workers are says how busy an area is; their names
/// and prices are none of a competitor's business, so they are dots only.
class WorkMapScreen extends ConsumerWidget {
  const WorkMapScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final here = ref.watch(customerLocationProvider).valueOrNull;
    final allJobs = ref.watch(openJobsProvider).valueOrNull ?? const <Job>[];
    final jobs = filterBySkill(allJobs, ref.watch(workSkillFilterProvider));
    final me = ref.watch(sessionProvider).user?.id;
    final others =
        (ref.watch(nearbyWorkersProvider).valueOrNull ?? const <Worker>[])
            .where((w) => w.userId != me)
            .toList();

    final centre = here == null
        ? null
        : LatLng(here.coords.lat, here.coords.lng);

    return Scaffold(
      body: Stack(
        children: [
          if (centre == null)
            const Center(child: CircularProgressIndicator.adaptive())
          else
            LayoutBuilder(
              builder: (context, box) => KaziMap(
                home: centre,
                height: box.maxHeight,
                // The summary card and skill chips float over the top.
                overlayTop: MediaQuery.paddingOf(context).top + 80,
                workers: others,
                workersAsDots: true,
                extraMarkers: [
                  for (final j in jobs)
                    Marker(
                      point: LatLng(j.address.lat, j.address.lng),
                      width: 132,
                      height: 34,
                      child: _JobPin(
                        job: j,
                        onTap: () => context.push('/jobs/${j.id}'),
                      ),
                    ),
                ],
              ),
            ),
          // A floating summary over the map, on the material, not a bar.
          SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: c.surface.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: context.kaziShadow,
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.map_rounded, color: c.brand, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            jobs.isEmpty
                                ? const TP(
                                    'No open jobs near you yet',
                                    'Bado hakuna kazi wazi karibu',
                                  )(lang)
                                : TP(
                                    '${jobs.length} open ${jobs.length == 1 ? 'job' : 'jobs'} near you',
                                    'Kazi ${jobs.length} wazi karibu nawe',
                                  )(lang),
                            style: sans(14, weight: 800, color: c.ink),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: c.ink3.withValues(alpha: 0.75),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              TP(
                                '${others.length} workers',
                                'wafanyakazi ${others.length}',
                              )(lang),
                              style: sans(12, weight: 700, color: c.ink3),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                // Over the map, so a worker with several skills can see just
                // the pins for one.
                SkillFilterBar(
                  jobs: allJobs,
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  bleed: 0,
                  gapBelow: 0,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _JobPin extends StatelessWidget {
  const _JobPin({required this.job, required this.onTap});
  final Job job;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Center(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: context.brandFill,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: c.surface, width: 2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.work_rounded, size: 13, color: Colors.white),
              const SizedBox(width: 5),
              Text(
                tsh(job.budgetMax),
                style: sans(12, weight: 800, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
