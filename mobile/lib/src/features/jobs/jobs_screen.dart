import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import 'job_card.dart';
import 'offer_card.dart';

class JobsScreen extends ConsumerStatefulWidget {
  const JobsScreen({super.key});

  @override
  ConsumerState<JobsScreen> createState() => _JobsScreenState();
}

enum _Tab { active, history, work }

class _JobsScreenState extends ConsumerState<JobsScreen> {
  /// Null until the person picks one, so the default can depend on who they
  /// are. A worker used to land on "Active", which lists jobs they posted as a
  /// customer — so a worker who has never hired anyone was shown an empty list
  /// and told to post a job, with their actual work a tab away.
  _Tab? _tab;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final isWorker = ref.watch(sessionProvider).user?.isWorker ?? false;
    final tab = _tab ?? (isWorker ? _Tab.work : _Tab.active);

    return Scaffold(
      appBar: AppBar(
        title: Text(S.jobsTab(lang)),
        actions: [
          TextButton.icon(
            onPressed: () => context.push('/jobs/new'),
            icon: Icon(Icons.add_rounded, color: c.brand),
            label: Text(S.newJob(lang), style: sans(14, weight: 700, color: c.brand)),
          ),
          const SizedBox(width: 8),
        ],
      ),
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
                  // A worker's reason for opening this screen is finding work,
                  // so it leads. "My work" described the smaller half of what
                  // the tab holds and read as work already assigned.
                  if (isWorker)
                    KaziChip(
                      label: const TP('Find work', 'Pata kazi')(lang),
                      selected: tab == _Tab.work,
                      onTap: () => setState(() => _tab = _Tab.work),
                    ),
                  KaziChip(
                    label: const TP('Active', 'Zinazoendelea')(lang),
                    selected: tab == _Tab.active,
                    onTap: () => setState(() => _tab = _Tab.active),
                  ),
                  KaziChip(
                    label: const TP('History', 'Zilizopita')(lang),
                    selected: tab == _Tab.history,
                    onTap: () => setState(() => _tab = _Tab.history),
                  ),
                ],
              ),
            ),
            Expanded(child: _body(tab, lang)),
          ],
        ),
      ),
    );
  }

  Widget _body(_Tab tab, Lang lang) {
    switch (tab) {
      case _Tab.active:
        return _list(ref.watch(activeJobsProvider), lang, activeJobsProvider);
      case _Tab.history:
        return _list(ref.watch(jobHistoryProvider), lang, jobHistoryProvider);
      case _Tab.work:
        return _workerBoard(lang);
    }
  }

  Widget _list(AsyncValue<List<dynamic>> async, Lang lang, ProviderBase<Object?> provider) {
    return async.when(
      loading: () => const Padding(padding: EdgeInsets.all(20), child: LoadingBlock()),
      error: (e, __) => Padding(padding: const EdgeInsets.all(20), child: ErrorNote('$e')),
      data: (rows) {
        if (rows.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(20),
            child: EmptyState(
              S.nothingYet(lang),
              action: FilledButton(
                onPressed: () => context.push('/jobs/new'),
                child: Text(S.postJob(lang)),
              ),
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(provider),
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
            itemCount: rows.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, i) => KaziReveal(
              index: i,
              child: JobCard(job: rows[i]),
            ),
          ),
        );
      },
    );
  }

  Widget _workerBoard(Lang lang) {
    final open = ref.watch(openJobsProvider);
    final mine = ref.watch(workerJobsProvider);

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(openJobsProvider);
        ref.invalidate(workerJobsProvider);
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        children: [
          const OfferInbox(),
          SectionHeader(S.openJobs(lang)),
          open.when(
            loading: () => const LoadingBlock(),
            error: (e, __) => ErrorNote('$e'),
            data: (rows) => rows.isEmpty
                ? EmptyState(S.nothingYet(lang))
                : Column(
                    children: [
                      for (final j in rows)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: JobCard(job: j),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 20),
          SectionHeader(const TP('Assigned to me', 'Nilizopewa')(lang)),
          mine.when(
            loading: () => const LoadingBlock(),
            error: (e, __) => ErrorNote('$e'),
            data: (rows) => rows.isEmpty
                // Specific, because "nothing yet" beside a full board of open
                // jobs reads as if the app has lost something.
                ? EmptyState(
                    const TP(
                      'No job assigned to you right now. Take one from the '
                          'board above.',
                      'Hakuna kazi uliyopewa kwa sasa. Chagua moja hapo juu.',
                    )(lang),
                  )
                : Column(
                    children: [
                      for (final j in rows)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: JobCard(job: j),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
