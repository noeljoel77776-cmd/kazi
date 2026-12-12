import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import 'history_filter.dart';
import 'job_card.dart';
import 'offer_card.dart';
import '../../widgets/skill_filter.dart';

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

  /// Search text typed but not yet sent: the server is asked once typing
  /// pauses, not on every key.
  String? _typed;
  Timer? _typing;

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  void _setHistory(HistoryFilter next) {
    final now = ref.read(historyFilterProvider);
    _typing?.cancel();
    if (next.query != now.query && next.copyWith(query: now.query) == now) {
      setState(() => _typed = next.query);
      _typing = Timer(const Duration(milliseconds: 350), () {
        if (!mounted) return;
        ref.read(historyFilterProvider.notifier).state = next;
        setState(() => _typed = null);
      });
      return;
    }
    setState(() => _typed = null);
    ref.read(historyFilterProvider.notifier).state = next;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final isWorker = ref.watch(sessionProvider).user?.isWorker ?? false;
    final tab = _tab ?? (isWorker ? _Tab.work : _Tab.active);

    return Scaffold(
      appBar: AppBar(
        title: Text(S.jobsTab(lang)),
        // Posting is for customers; a worker's account takes jobs.
        actions: [
          if (!isWorker) ...[
            TextButton.icon(
              onPressed: () => context.push('/jobs/new'),
              icon: Icon(Icons.add_rounded, color: c.brand),
              label: Text(
                S.newJob(lang),
                style: sans(14, weight: 700, color: c.brand),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
      body: SafeArea(
        // The tab bar is translucent and content scrolls under it; the
        // lists add its height to their own bottom padding instead.
        bottom: false,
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
        return _historyList(lang);
      case _Tab.work:
        return _workerBoard(lang);
    }
  }

  Widget _list(
    AsyncValue<List<dynamic>> async,
    Lang lang,
    ProviderBase<Object?> provider,
  ) {
    return async.when(
      loading: () =>
          const Padding(padding: EdgeInsets.all(20), child: LoadingBlock()),
      error: (e, __) =>
          Padding(padding: const EdgeInsets.all(20), child: ErrorNote('$e')),
      data: (rows) {
        if (rows.isEmpty) {
          final isWorker = ref.read(sessionProvider).user?.isWorker ?? false;
          return Padding(
            padding: const EdgeInsets.all(20),
            child: isWorker
                ? EmptyState(
                    const TP(
                      'Jobs you take show up here. Find one on the board.',
                      'Kazi unazochukua zitaonekana hapa. Tafuta moja kwenye ubao.',
                    )(lang),
                    action: FilledButton(
                      onPressed: () => setState(() => _tab = _Tab.work),
                      child: Text(const TP('Find work', 'Pata kazi')(lang)),
                    ),
                  )
                : EmptyState(
                    S.nothingYet(lang),
                    action: FilledButton(
                      onPressed: () => context.push('/jobs/new'),
                      child: Text(S.postJob(lang)),
                    ),
                  ),
          );
        }
        return RefreshIndicator.adaptive(
          onRefresh: () async => ref.invalidate(provider),
          child: Builder(
            builder: (context) {
              // A team request is one card, not one per person.
              final items = foldTeams(rows.cast<Job>());
              return ListView.separated(
                padding: EdgeInsets.fromLTRB(
                  20,
                  18,
                  20,
                  24 + context.navClearance,
                ),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) => KaziReveal(
                  index: i,
                  child: items[i] is Job
                      ? JobCard(job: items[i] as Job)
                      : TeamCard(jobs: items[i] as List<Job>),
                ),
              );
            },
          ),
        );
      },
    );
  }

  /// History with search, status, period, service and sort — a long record
  /// of finished work is only useful if the one job you want can be found.
  /// The server does the finding and sends a page at a time; the next page
  /// loads as the end of the list comes into view.
  Widget _historyList(Lang lang) {
    final async = ref.watch(jobHistoryProvider);
    final saved = ref.watch(historyFilterProvider);
    final filter = _typed == null ? saved : saved.copyWith(query: _typed);
    final page = async.valueOrNull;
    if (page == null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: async.hasError
            ? ErrorNote(
                '${async.error}',
                onRetry: () => ref.invalidate(jobHistoryProvider),
              )
            : const LoadingBlock(),
      );
    }
    if (page.counts['all'] == 0 && saved.active == 0) {
      // Nothing finished yet at all: the same welcome as an empty list.
      return _list(const AsyncData(<Object>[]), lang, jobHistoryProvider);
    }
    final jobs = page.items;
    // Header, the jobs, then a footer: spinner, "that's everything" or the
    // no-match message.
    return RefreshIndicator.adaptive(
      onRefresh: () => ref.refresh(jobHistoryProvider.future),
      child: ListView.builder(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 24 + context.navClearance),
        itemCount: jobs.length + 2,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HistoryFilterBar(
                  page: page,
                  filter: filter,
                  lang: lang,
                  onChanged: _setHistory,
                ),
                SizedBox(
                  height: 4,
                  child: async.isLoading
                      ? const LinearProgressIndicator(minHeight: 2)
                      : null,
                ),
              ],
            );
          }
          if (i <= jobs.length) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: KaziReveal(
                index: i - 1,
                child: JobCard(job: jobs[i - 1]),
              ),
            );
          }
          if (jobs.isEmpty) {
            return Padding(
              padding: const EdgeInsets.only(top: 20),
              child: EmptyState(
                const TP(
                  'No jobs match these filters.',
                  'Hakuna kazi inayolingana na vichujio hivi.',
                )(lang),
                action: OutlinedButton(
                  onPressed: () => _setHistory(const HistoryFilter()),
                  child: Text(const TP('Clear filters', 'Futa vichujio')(lang)),
                ),
              ),
            );
          }
          if (page.hasMore) {
            // Built only when it scrolls near view: that is the cue to fetch.
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => ref.read(jobHistoryProvider.notifier).loadMore(),
            );
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2.4),
                ),
              ),
            );
          }
          return const SizedBox(height: 8);
        },
      ),
    );
  }

  Widget _workerBoard(Lang lang) {
    final open = ref.watch(openJobsProvider);
    final mine = ref.watch(workerJobsProvider);

    return RefreshIndicator.adaptive(
      onRefresh: () async {
        ref.invalidate(openJobsProvider);
        ref.invalidate(workerJobsProvider);
      },
      child: ListView(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 24 + context.navClearance),
        children: [
          const OfferInbox(),
          SectionHeader(S.openJobs(lang)),
          open.when(
            loading: () => const LoadingBlock(),
            error: (e, __) => ErrorNote('$e'),
            data: (all) {
              final rows = filterBySkill(
                all,
                ref.watch(workSkillFilterProvider),
              );
              return Column(
                children: [
                  SkillFilterBar(jobs: all),
                  rows.isEmpty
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
                ],
              );
            },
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
