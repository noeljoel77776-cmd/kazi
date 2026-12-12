import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/i18n.dart';
import '../data/models.dart';
import '../state/providers.dart';
import 'common.dart';

/// Jobs narrowed to the worker's chosen skill, or all of them.
List<Job> filterBySkill(List<Job> jobs, String? slug) =>
    slug == null ? jobs : jobs.where((j) => j.service.slug == slug).toList();

/// "All · Gardening 3 · Cleaning 1": one chip per skill the worker has, with
/// how many open jobs each would show.
///
/// Hidden for a worker with a single skill — a filter with one option is not
/// a choice. The counts let someone see where the work is before tapping.
class SkillFilterBar extends ConsumerWidget {
  const SkillFilterBar({
    super.key,
    required this.jobs,
    this.padding = EdgeInsets.zero,
    this.bleed = 20,
    this.gapBelow = 12,
  });

  /// The unfiltered jobs, for the counts.
  final List<Job> jobs;
  final EdgeInsets padding;

  /// How far the row reaches past its parent's side padding, so chips scroll
  /// to the screen edge instead of being cut at the page margin. Zero where
  /// the bar already spans the screen (over the map).
  final double bleed;

  /// Room before the jobs below — the first card sat right on the chips.
  final double gapBelow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(langProvider);
    final skills =
        ref.watch(myWorkerProfileProvider).valueOrNull?.skills ?? const [];
    if (skills.length < 2) return const SizedBox.shrink();
    final selected = ref.watch(workSkillFilterProvider);
    // A filter left on a skill they no longer have would hide everything.
    final active = skills.any((s) => s.slug == selected) ? selected : null;
    int count(String slug) => jobs.where((j) => j.service.slug == slug).length;

    final row = SizedBox(
      height: 52,
      child: ListView(
        key: const Key('skill-filter'),
        scrollDirection: Axis.horizontal,
        padding: padding.add(EdgeInsets.symmetric(horizontal: bleed)),
        children: [
          KaziChip(
            label: '${S.all(lang)} ${jobs.length}',
            selected: active == null,
            onTap: () =>
                ref.read(workSkillFilterProvider.notifier).state = null,
          ),
          for (final s in skills) ...[
            const SizedBox(width: 8),
            KaziChip(
              label:
                  '${lang == Lang.sw ? s.nameSw : s.nameEn} ${count(s.slug)}',
              selected: active == s.slug,
              onTap: () =>
                  ref.read(workSkillFilterProvider.notifier).state = s.slug,
            ),
          ],
        ],
      ),
    );

    return Padding(
      padding: EdgeInsets.only(bottom: gapBelow),
      child: bleed == 0
          ? row
          : SizedBox(
              height: 52,
              child: LayoutBuilder(
                builder: (context, box) => OverflowBox(
                  minWidth: box.maxWidth + bleed * 2,
                  maxWidth: box.maxWidth + bleed * 2,
                  child: row,
                ),
              ),
            ),
    );
  }
}
