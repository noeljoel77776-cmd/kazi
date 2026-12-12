import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/service_icons.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import 'job_card.dart';

/// One line of the form: a kind of work, how many people, the pay each.
class _Line {
  _Line({this.workers = 2});

  Service? service;
  int workers;
  final task = TextEditingController();
  final min = TextEditingController();
  final max = TextEditingController();
  String duration = '';

  void dispose() {
    task.dispose();
    min.dispose();
    max.dispose();
  }

  int? get minAmount =>
      int.tryParse(min.text.replaceAll(RegExp(r'[^0-9]'), ''));
  int? get maxAmount =>
      int.tryParse(max.text.replaceAll(RegExp(r'[^0-9]'), ''));
}

const _durations = [
  TP('2 hours', 'Saa 2'),
  TP('Half a day', 'Nusu siku'),
  TP('A full day', 'Siku nzima'),
];

/// "I need several people": one request, the same task for all of them or
/// different tasks, each with its own number of people and pay.
class TeamRequestScreen extends ConsumerStatefulWidget {
  const TeamRequestScreen({super.key});

  @override
  ConsumerState<TeamRequestScreen> createState() => _TeamRequestScreenState();
}

class _TeamRequestScreenState extends ConsumerState<TeamRequestScreen> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _lines = <_Line>[_Line()];
  DateTime _when = DateTime.now()
      .add(const Duration(days: 1))
      .copyWith(hour: 8, minute: 0);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  int get _people => _lines.fold(0, (n, l) => n + l.workers);

  int get _top => _lines.fold(0, (n, l) => n + l.workers * (l.maxAmount ?? 0));

  String? _problem(Lang lang) {
    if (_title.text.trim().length < 3) {
      return const TP('Give the request a short title.', 'Ipe ombi jina fupi.')(
        lang,
      );
    }
    if (_description.text.trim().isEmpty) {
      return const TP('Say what the work is.', 'Eleza kazi ni nini.')(lang);
    }
    for (final l in _lines) {
      if (l.service == null) {
        return const TP(
          'Choose the kind of work for each line.',
          'Chagua aina ya kazi kwa kila mstari.',
        )(lang);
      }
      if (l.task.text.trim().isEmpty) {
        return const TP(
          'Say the task for each line.',
          'Eleza kazi kwa kila mstari.',
        )(lang);
      }
      if (l.duration.isEmpty) {
        return const TP(
          'Say roughly how long each line takes.',
          'Sema muda wa kila mstari.',
        )(lang);
      }
      final lo = l.minAmount, hi = l.maxAmount;
      if (lo == null || hi == null) {
        return const TP(
          'Give the pay per person for each line.',
          'Weka malipo kwa kila mtu kwa kila mstari.',
        )(lang);
      }
      if (hi < lo) {
        return const TP(
          'The highest pay must be at least the lowest.',
          'Malipo ya juu lazima yawe sawa au zaidi ya ya chini.',
        )(lang);
      }
    }
    if (_people < 2) {
      return const TP(
        'A team request is for two or more people.',
        'Ombi la timu ni kwa watu wawili au zaidi.',
      )(lang);
    }
    return null;
  }

  Future<void> _post() async {
    final lang = ref.read(langProvider);
    final problem = _problem(lang);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final place = ref.read(currentPlaceProvider).valueOrNull;
    final addresses =
        ref.read(addressesProvider).valueOrNull ?? const <Address>[];
    final saved =
        addresses.where((a) => a.isDefault).firstOrNull ??
        addresses.firstOrNull;
    if (place == null && saved == null) {
      setState(
        () => _error = const TP(
          'Still finding your location — try again in a moment.',
          'Bado tunatafuta eneo lako — jaribu tena punde.',
        )(lang),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await ref.read(apiProvider).createTeamRequest({
        'title': _title.text.trim(),
        'description': _description.text.trim(),
        if (place != null) ...{
          'lat': place.lat,
          'lng': place.lng,
          'address_label': place.label,
        } else
          'address_id': saved!.id,
        'scheduled_for': _when.toUtc().toIso8601String(),
        'roles': [
          for (final l in _lines)
            {
              'service_slug': l.service!.slug,
              'task': l.task.text.trim(),
              'workers': l.workers,
              'estimated_duration': l.duration,
              'budget_min': l.minAmount,
              'budget_max': l.maxAmount,
            },
        ],
      });
      HapticFeedback.mediumImpact();
      ref.invalidate(activeJobsProvider);
      if (mounted) context.pushReplacement('/team-requests/$id');
    } on ApiException catch (e) {
      setState(() {
        _error = e.message;
        _busy = false;
      });
    }
  }

  Future<void> _pickWhen() async {
    final day = await showDatePicker(
      context: context,
      initialDate: _when,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 90)),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_when),
    );
    if (time == null) return;
    setState(
      () => _when = DateTime(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Future<void> _pickService(_Line line) async {
    final lang = ref.read(langProvider);
    final services =
        ref.read(servicesProvider).valueOrNull ?? const <Service>[];
    final picked = await showModalBottomSheet<Service>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (_, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            for (final s in services)
              ListTile(
                leading: Icon(serviceIcon(s.slug), color: sheet.kazi.brand),
                title: Text(s.name(lang == Lang.sw)),
                onTap: () => Navigator.of(sheet).pop(s),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    setState(() {
      line.service = picked;
      if (line.min.text.isEmpty) line.min.text = amountOnly(picked.basePrice);
      if (line.max.text.isEmpty) {
        line.max.text = amountOnly((picked.basePrice * 1.4).round());
      }
      if (line.task.text.isEmpty) line.task.text = picked.name(lang == Lang.sw);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    ref.watch(currentPlaceProvider);
    ref.watch(servicesProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(const TP('Request a team', 'Omba timu')(lang)),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  Text(
                    const TP(
                      'Several people, one request',
                      'Watu kadhaa, ombi moja',
                    )(lang),
                    style: display(24, weight: 700, color: c.ink),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    const TP(
                      'The same task for everyone, or different tasks — each with its own number of people and pay. Each person is hired, tracked and paid on their own.',
                      'Kazi moja kwa wote, au kazi tofauti — kila moja na idadi yake ya watu na malipo. Kila mtu anaajiriwa, kufuatiliwa na kulipwa peke yake.',
                    )(lang),
                    style: sans(14, color: c.ink2, height: 1.5),
                  ),
                  const SizedBox(height: 18),
                  _label(const TP('Title', 'Jina')(lang), c),
                  TextField(
                    key: const Key('team-title'),
                    controller: _title,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: const TP(
                        'e.g. Clean-up after the wedding',
                        'mfano Usafi baada ya harusi',
                      )(lang),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _label(
                    const TP('What is the work?', 'Kazi ni ipi?')(lang),
                    c,
                  ),
                  TextField(
                    controller: _description,
                    minLines: 2,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: const TP(
                        'Where, what, anything to bring',
                        'Wapi, nini, cha kuleta',
                      )(lang),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _label(const TP('When', 'Lini')(lang), c),
                  OutlinedButton.icon(
                    onPressed: _pickWhen,
                    icon: const Icon(Icons.event_rounded, size: 20),
                    label: Text('${shortDate(_when)} · ${timeOfDay(_when)}'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    const TP('Who you need', 'Unahitaji nani')(lang),
                    style: display(18, weight: 700, color: c.ink),
                  ),
                  const SizedBox(height: 10),
                  for (final (i, line) in _lines.indexed) ...[
                    _LineCard(
                      line: line,
                      index: i,
                      lang: lang,
                      onPickService: () => _pickService(line),
                      onChanged: () => setState(() {}),
                      onRemove: _lines.length > 1
                          ? () => setState(() {
                              _lines.removeAt(i).dispose();
                            })
                          : null,
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_lines.length < 10)
                    OutlinedButton.icon(
                      key: const Key('team-add-line'),
                      onPressed: () =>
                          setState(() => _lines.add(_Line(workers: 1))),
                      icon: const Icon(Icons.add_rounded),
                      label: Text(
                        const TP(
                          'Add another kind of work',
                          'Ongeza aina nyingine ya kazi',
                        )(lang),
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                    ),
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    ErrorNote(_error!),
                  ],
                ],
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: c.bg,
                border: Border(top: BorderSide(color: c.line)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.groups_rounded, size: 18, color: c.brand),
                        const SizedBox(width: 6),
                        Text(
                          TP(
                            '$_people ${_people == 1 ? 'person' : 'people'}',
                            'Watu $_people',
                          )(lang),
                          style: sans(13.5, weight: 700, color: c.ink2),
                        ),
                        const Spacer(),
                        if (_top > 0)
                          Text(
                            TP('Up to ${tsh(_top)}', 'Hadi ${tsh(_top)}')(lang),
                            style: sans(14, weight: 800, color: c.ink),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      key: const Key('team-post'),
                      onPressed: _busy ? null : _post,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(54),
                      ),
                      child: _busy
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              const TP('Post the request', 'Tuma ombi')(lang),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String text, KaziColors c) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: sans(13, weight: 700, color: c.ink)),
  );
}

class _LineCard extends StatelessWidget {
  const _LineCard({
    required this.line,
    required this.index,
    required this.lang,
    required this.onPickService,
    required this.onChanged,
    this.onRemove,
  });

  final _Line line;
  final int index;
  final Lang lang;
  final VoidCallback onPickService;
  final VoidCallback onChanged;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(KaziRadius.card),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: onPickService,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: c.brandSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            line.service == null
                                ? Icons.category_outlined
                                : serviceIcon(line.service!.slug),
                            color: c.brand,
                            size: 19,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            line.service?.name(lang == Lang.sw) ??
                                const TP(
                                  'Choose the kind of work',
                                  'Chagua aina ya kazi',
                                )(lang),
                            style: sans(
                              15,
                              weight: 700,
                              color: line.service == null ? c.ink3 : c.ink,
                            ),
                          ),
                        ),
                        Icon(Icons.expand_more_rounded, color: c.ink3),
                      ],
                    ),
                  ),
                ),
              ),
              if (onRemove != null)
                IconButton(
                  tooltip: const TP('Remove', 'Ondoa')(lang),
                  onPressed: onRemove,
                  icon: Icon(Icons.close_rounded, color: c.ink3),
                ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: line.task,
            onChanged: (_) => onChanged(),
            decoration: InputDecoration(
              hintText: const TP(
                'Task, e.g. Clean the hall',
                'Kazi, mfano Safisha ukumbi',
              )(lang),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  const TP('How many people', 'Watu wangapi')(lang),
                  style: sans(13.5, weight: 700, color: c.ink),
                ),
              ),
              _Stepper(
                value: line.workers,
                onChanged: (v) {
                  line.workers = v;
                  onChanged();
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            const TP('Pay per person', 'Malipo kwa kila mtu')(lang),
            style: sans(13, weight: 700, color: c.ink),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: line.min,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => onChanged(),
                  decoration: const InputDecoration(prefixText: 'TSh '),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text('–', style: sans(16, weight: 700, color: c.ink3)),
              ),
              Expanded(
                child: TextField(
                  controller: line.max,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => onChanged(),
                  decoration: const InputDecoration(prefixText: 'TSh '),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final d in _durations)
                KaziChip(
                  label: d(lang),
                  selected: line.duration == d(lang),
                  onTap: () {
                    line.duration = d(lang);
                    onChanged();
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    Widget button(IconData icon, int next, bool enabled) => Material(
      color: enabled ? c.surface2 : c.surface2.withValues(alpha: 0.4),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                onChanged(next);
              }
            : null,
        child: SizedBox.square(
          dimension: 38,
          child: Icon(icon, size: 20, color: enabled ? c.ink : c.ink3),
        ),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(Icons.remove_rounded, value - 1, value > 1),
        SizedBox(
          width: 46,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: sans(18, weight: 800, color: c.ink),
          ),
        ),
        button(Icons.add_rounded, value + 1, value < 100),
      ],
    );
  }
}

/// The customer's view of a team request: places filling up, offers to
/// accept per kind of work, and each person hired, linked to their own job.
class TeamDetailScreen extends ConsumerWidget {
  const TeamDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(langProvider);
    final async = ref.watch(teamRequestProvider(id));
    return Scaffold(
      appBar: AppBar(
        title: Text(
          async.valueOrNull?.title ??
              const TP('Team request', 'Ombi la timu')(lang),
        ),
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: () => ref.refresh(teamRequestProvider(id).future),
        child: async.when(
          loading: () => ListView(
            padding: const EdgeInsets.all(20),
            children: const [LoadingBlock(height: 200)],
          ),
          error: (e, _) => ListView(
            padding: const EdgeInsets.all(20),
            children: [
              ErrorNote(
                '$e',
                onRetry: () => ref.invalidate(teamRequestProvider(id)),
              ),
            ],
          ),
          data: (t) => _TeamBody(team: t, lang: lang),
        ),
      ),
    );
  }
}

class _TeamBody extends ConsumerStatefulWidget {
  const _TeamBody({required this.team, required this.lang});

  final TeamRequest team;
  final Lang lang;

  @override
  ConsumerState<_TeamBody> createState() => _TeamBodyState();
}

class _TeamBodyState extends ConsumerState<_TeamBody> {
  String? _busy;
  String? _error;

  Future<void> _do(String key, Future<void> Function() action) async {
    setState(() {
      _busy = key;
      _error = null;
    });
    try {
      await action();
      HapticFeedback.mediumImpact();
      ref
        ..invalidate(teamRequestProvider(widget.team.id))
        ..invalidate(activeJobsProvider);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final t = widget.team;
    final lang = widget.lang;
    final sw = lang == Lang.sw;
    final progress = t.places == 0 ? 0.0 : t.filled / t.places;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(KaziRadius.card + 4),
            gradient: LinearGradient(
              colors: [context.brandFill, context.brandFillDeep],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                TP(
                  '${t.filled} of ${t.places} people hired',
                  'Watu ${t.filled} kati ya ${t.places} wameajiriwa',
                )(lang),
                style: display(22, weight: 800, color: Colors.white),
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 8,
                  backgroundColor: Colors.white.withValues(alpha: 0.2),
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                [
                  if (t.open > 0)
                    TP('${t.open} places open', 'Nafasi ${t.open} wazi')(lang),
                  if (t.cancelled > 0)
                    TP('${t.cancelled} closed', '${t.cancelled} zimefungwa')(
                      lang,
                    ),
                  if (t.address != null) t.address!,
                ].join(' · '),
                style: sans(
                  13,
                  weight: 600,
                  color: Colors.white.withValues(alpha: 0.85),
                ),
              ),
            ],
          ),
        ),
        if (_error != null) ...[const SizedBox(height: 12), ErrorNote(_error!)],
        for (final role in t.roles) ...[
          const SizedBox(height: 22),
          Row(
            children: [
              Icon(serviceIcon(role.serviceSlug), color: c.brand, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  role.task,
                  style: display(17, weight: 700, color: c.ink),
                ),
              ),
              Text(
                '${role.filled}/${role.places}',
                style: sans(15, weight: 800, color: c.ink2),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${sw ? role.serviceSw : role.serviceEn} · ${tsh(role.budgetMin)} – ${amountOnly(role.budgetMax)} ${const TP('each', 'kila mmoja')(lang)}',
            style: sans(13, color: c.ink3),
          ),
          const SizedBox(height: 10),
          if (role.offers.isNotEmpty) ...[
            Text(
              TP(
                '${role.offers.length} ${role.offers.length == 1 ? 'offer' : 'offers'} waiting',
                'Bei ${role.offers.length} zinasubiri',
              )(lang),
              style: sans(13, weight: 800, color: c.accentInk),
            ),
            const SizedBox(height: 8),
            for (final o in role.offers)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: KaziCard(
                  child: Row(
                    children: [
                      Avatar(o.workerInitials, tone: true, size: 42),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              o.workerName,
                              style: sans(14.5, weight: 700, color: c.ink),
                            ),
                            Text(
                              '★ ${o.workerRating.toStringAsFixed(1)} · ${o.workerCompletedJobs} ${const TP('jobs', 'kazi')(lang)}',
                              style: sans(12.5, color: c.ink3),
                            ),
                          ],
                        ),
                      ),
                      FilledButton(
                        onPressed: _busy != null || role.filled >= role.places
                            ? null
                            : () => _do(
                                o.id,
                                () => ref
                                    .read(apiProvider)
                                    .acceptBidOn(o.jobId, o.id),
                              ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 40),
                        ),
                        child: _busy == o.id
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.4,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                TP(
                                  'Hire · ${tsh(o.currentAmount)}',
                                  'Ajiri · ${tsh(o.currentAmount)}',
                                )(lang),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
          ] else if (role.filled < role.places)
            Text(
              const TP(
                'Waiting for offers — nearby workers have been told.',
                'Tunasubiri bei — mafundi wa karibu wamearifiwa.',
              )(lang),
              style: sans(13, color: c.ink3),
            ),
          for (final s in role.slots.where((s) => s.worker != null))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: KaziCard(
                onTap: () => context.push('/jobs/${s.jobId}'),
                child: Row(
                  children: [
                    Avatar(s.worker!.initials, tone: true, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.worker!.name,
                            style: sans(14.5, weight: 700, color: c.ink),
                          ),
                          Text(
                            statusDisplay(s.status, lang).label,
                            style: sans(12.5, weight: 600, color: c.brand),
                          ),
                        ],
                      ),
                    ),
                    if (s.agreedPrice != null)
                      Text(
                        tsh(s.agreedPrice!),
                        style: sans(14, weight: 800, color: c.ink),
                      ),
                    Icon(Icons.chevron_right_rounded, color: c.ink3),
                  ],
                ),
              ),
            ),
        ],
        if (t.open > 0) ...[
          const SizedBox(height: 26),
          Text(
            const TP('Have enough people?', 'Una watu wa kutosha?')(lang),
            textAlign: TextAlign.center,
            style: sans(13, weight: 700, color: c.ink3),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('team-close'),
            onPressed: _busy != null
                ? null
                : () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (d) => AlertDialog(
                        title: Text(
                          const TP(
                            'Close the open places?',
                            'Funga nafasi zilizo wazi?',
                          )(lang),
                        ),
                        content: Text(
                          const TP(
                            'Nobody else will be hired for this request. People already hired keep their jobs.',
                            'Hakuna mwingine atakayeajiriwa kwa ombi hili. Walioajiriwa wanabaki na kazi zao.',
                          )(lang),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(d).pop(false),
                            child: Text(
                              const TP('Keep open', 'Acha wazi')(lang),
                            ),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.of(d).pop(true),
                            child: Text(
                              const TP('Close them', 'Zifunge')(lang),
                            ),
                          ),
                        ],
                      ),
                    );
                    if (ok == true) {
                      await _do(
                        'close',
                        () => ref.read(apiProvider).closeTeamRequest(t.id),
                      );
                    }
                  },
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
            ),
            child: Text(
              TP(
                'Close the ${t.open} open places',
                'Funga nafasi ${t.open} zilizo wazi',
              )(lang),
            ),
          ),
        ],
      ],
    );
  }
}
