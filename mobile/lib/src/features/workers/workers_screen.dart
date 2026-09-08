import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import 'worker_row.dart';

/// Filtered directory. The list itself is fetched here rather than through a
/// family provider so the filter state stays local to the screen.
final _filteredWorkersProvider =
    FutureProvider.autoDispose.family<List<Worker>, ({String? service, bool verifiedOnly})>(
  (ref, filter) {
    final home = ref.watch(homeAddressProvider);
    return ref.watch(apiProvider).workers(
          lat: home?.lat,
          lng: home?.lng,
          service: filter.service,
          verifiedOnly: filter.verifiedOnly,
        );
  },
);

class WorkersScreen extends ConsumerStatefulWidget {
  const WorkersScreen({super.key});

  @override
  ConsumerState<WorkersScreen> createState() => _WorkersScreenState();
}

class _WorkersScreenState extends ConsumerState<WorkersScreen> {
  String? _service;
  bool _verifiedOnly = false;

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(langProvider);
    final services = ref.watch(servicesProvider).valueOrNull ?? const <Service>[];
    final workers = ref.watch(
      _filteredWorkersProvider((service: _service, verifiedOnly: _verifiedOnly)),
    );

    return Scaffold(
      appBar: AppBar(title: Text(S.workers(lang))),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                children: [
                  KaziChip(
                    label: S.all(lang),
                    selected: _service == null,
                    onTap: () => setState(() => _service = null),
                  ),
                  for (final s in services)
                    KaziChip(
                      label: s.name(lang == Lang.sw),
                      selected: _service == s.slug,
                      onTap: () => setState(() => _service = s.slug),
                    ),
                ],
              ),
            ),
            // A chip, not a checkbox: it filters the same list as the row
            // above it, and a square tick beside a row of pills reads as a
            // different kind of control than it is.
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
              child: Align(
                alignment: Alignment.centerLeft,
                child: KaziChip(
                  label: S.verifiedOnly(lang),
                  icon: Icons.verified_outlined,
                  selected: _verifiedOnly,
                  onTap: () => setState(() => _verifiedOnly = !_verifiedOnly),
                ),
              ),
            ),
            Expanded(
              child: workers.when(
                loading: () => const Padding(padding: EdgeInsets.all(20), child: LoadingBlock()),
                error: (e, __) =>
                    Padding(padding: const EdgeInsets.all(20), child: ErrorNote('$e')),
                data: (rows) => rows.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(20),
                        child: EmptyState(
                          const TP(
                            'No workers match that filter.',
                            'Hakuna wafanyakazi wanaolingana.',
                          )(lang),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                        itemCount: rows.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, i) => KaziReveal(
                          index: i,
                          child: WorkerRow(worker: rows[i]),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
