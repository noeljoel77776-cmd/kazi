import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/location.dart';
import '../../core/service_icons.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/media_picker.dart';

/// One-tap answers for "how long", in the customer's language.
const _durations = [
  TP('1 hour', 'Saa 1'),
  TP('2 hours', 'Saa 2'),
  TP('Half a day', 'Nusu siku'),
  TP('A full day', 'Siku nzima'),
];

const _examples = [
  (
    TP('Cut the grass', 'Kata nyasi'),
    'I need someone to cut the grass around my house.',
  ),
  (
    TP('Fix a leaking tap', 'Rekebisha bomba'),
    'Bomba la jikoni linavuja maji, nahitaji fundi leo.',
  ),
  (
    TP('Move furniture', 'Hamisha samani'),
    'Move a fridge, a sofa and six boxes from Mikocheni to Kinondoni.',
  ),
];

class NewJobScreen extends ConsumerStatefulWidget {
  const NewJobScreen({super.key});

  @override
  ConsumerState<NewJobScreen> createState() => _NewJobScreenState();
}

class _NewJobScreenState extends ConsumerState<NewJobScreen> {
  final _description = TextEditingController();
  final _task = TextEditingController();
  final _duration = TextEditingController(text: '2 hours');
  final _budgetMin = TextEditingController(text: amountOnly(15000));
  final _budgetMax = TextEditingController(text: amountOnly(25000));

  /// A budget box's value: shown grouped ("15,000"), read as digits.
  int? _amount(TextEditingController c) =>
      int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), ''));

  bool _reviewStep = false;
  bool _busy = false;
  String? _error;
  AssistResult? _assist;
  String? _serviceSlug;
  String? _addressId;
  bool _useSavedAddress = false;
  String _mode = 'bid';
  List<Media> _photos = const [];

  @override
  void dispose() {
    _description.dispose();
    _task.dispose();
    _duration.dispose();
    _budgetMin.dispose();
    _budgetMax.dispose();
    super.dispose();
  }

  Future<void> _analyse() async {
    final lang = ref.read(langProvider);
    if (_description.text.trim().isEmpty) {
      setState(() => _error = S.describeFirst(lang));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(apiProvider)
          .assist(_description.text.trim());
      final services =
          ref.read(servicesProvider).valueOrNull ?? const <Service>[];
      final match = services.where(
        (s) => s.nameEn.toLowerCase() == result.category.toLowerCase(),
      );
      setState(() {
        _assist = result;
        _task.text = result.task;
        _duration.text = result.duration;
        _budgetMin.text = amountOnly(result.priceMin);
        _budgetMax.text = amountOnly(result.priceMax);
        _serviceSlug = match.isNotEmpty
            ? match.first.slug
            : services.firstOrNull?.slug;
        _reviewStep = true;
      });
    } on ApiException {
      setState(() => _error = S.assistUnavailable(lang));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// What is wrong with the form, in words, or null when it can be posted.
  /// Checked here so a mistake is named on the spot rather than coming back
  /// from the server as a bare "422".
  String? _problem(Lang lang) {
    final min = _amount(_budgetMin);
    final max = _amount(_budgetMax);
    final checks = <(bool, TP)>[
      (
        _serviceSlug == null,
        const TP('Choose the kind of work.', 'Chagua aina ya kazi.'),
      ),
      (
        _task.text.trim().isEmpty,
        const TP('Give the job a short title.', 'Ipe kazi jina fupi.'),
      ),
      (
        _task.text.trim().length > 120,
        const TP('The title is too long.', 'Jina ni refu mno.'),
      ),
      (
        _description.text.trim().isEmpty,
        const TP('Describe the job.', 'Eleza kazi.'),
      ),
      (
        _duration.text.trim().isEmpty,
        const TP('Say roughly how long it takes.', 'Sema itachukua muda gani.'),
      ),
      (
        min == null || max == null,
        const TP(
          'Enter your lowest and highest price.',
          'Weka bei ya chini na ya juu.',
        ),
      ),
      (
        min != null && max != null && max < min,
        const TP(
          'The highest price must be the same as or more than the lowest.',
          'Bei ya juu lazima iwe sawa au zaidi ya bei ya chini.',
        ),
      ),
    ];
    for (final (failed, message) in checks) {
      if (failed) return message(lang);
    }
    return null;
  }

  Future<void> _post() async {
    final problem = _problem(ref.read(langProvider));
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final place = ref.read(currentPlaceProvider).valueOrNull;
    if (!_useSavedAddress && place == null) {
      setState(
        () => _error = const TP(
          'Still finding your location — try again in a moment.',
          'Bado tunatafuta eneo lako — jaribu tena punde.',
        )(ref.read(langProvider)),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final job = await ref.read(apiProvider).createJob({
        'description': _description.text.trim(),
        'service_slug': _serviceSlug,
        'task': _task.text.trim(),
        'estimated_duration': _duration.text.trim(),
        'budget_min': _amount(_budgetMin) ?? 0,
        'budget_max': _amount(_budgetMax) ?? 0,
        if (_useSavedAddress && _addressId != null)
          'address_id': _addressId
        else ...{
          'lat': place?.lat,
          'lng': place?.lng,
          'address_label': place?.label,
        },
        'mode': _mode,
        'photos': [for (final p in _photos) p.id],
        'scheduled_for': DateTime.now()
            .toUtc()
            .add(const Duration(hours: 3))
            .toIso8601String(),
        if (_assist != null)
          'assist': {
            'category': _assist!.category,
            'task': _assist!.task,
            'duration': _assist!.duration,
            'price_min': _assist!.priceMin,
            'price_max': _assist!.priceMax,
            'notes': _assist!.notes,
            'source': _assist!.source,
          },
      });
      HapticFeedback.mediumImpact();
      ref.invalidate(activeJobsProvider);
      if (mounted) context.pushReplacement('/jobs/${job.id}');
    } on ApiException catch (e) {
      setState(() {
        _error = e.message;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(langProvider);
    final addresses = ref.watch(addressesProvider);
    // The phone already knows where the customer is, so the location fills
    // itself; a saved address is the alternative, not the default.
    ref.watch(currentPlaceProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(_reviewStep ? S.reviewTitle(lang) : S.postJob(lang)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () =>
              _reviewStep ? setState(() => _reviewStep = false) : context.pop(),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            _StepBar(step: _reviewStep ? 2 : 1, lang: lang),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: _reviewStep
                    ? KeyedSubtree(
                        key: const ValueKey('review'),
                        child: _review(lang, addresses),
                      )
                    : KeyedSubtree(
                        key: const ValueKey('describe'),
                        child: _describe(lang),
                      ),
              ),
            ),
            // Pinned, so the next step is always one thumb-reach away and
            // rides above the keyboard instead of hiding under the form.
            _BottomBar(child: _reviewStep ? _postBar(lang) : _analyseBar(lang)),
          ],
        ),
      ),
    );
  }

  Widget _analyseBar(Lang lang) {
    final c = context.kazi;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          key: const Key('analyse-job'),
          onPressed: _busy ? null : _analyse,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
          child: _busy
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(S.analysing(lang)),
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.auto_awesome_rounded, size: 18),
                    const SizedBox(width: 8),
                    Text(S.analyse(lang)),
                  ],
                ),
        ),
        const SizedBox(height: 8),
        Text(
          S.changeLater(lang),
          textAlign: TextAlign.center,
          style: sans(12, color: c.ink3),
        ),
      ],
    );
  }

  Widget _postBar(Lang lang) {
    final c = context.kazi;
    final min = _amount(_budgetMin);
    final max = _amount(_budgetMax);
    final range = min == null || max == null
        ? null
        : (min == max ? tsh(min) : '${tsh(min)} – ${amountOnly(max)}');
    final mode = _mode == 'instant' ? S.instantJob(lang) : S.takeBids(lang);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              _mode == 'instant' ? Icons.bolt_rounded : Icons.bar_chart_rounded,
              size: 16,
              color: c.brand,
            ),
            const SizedBox(width: 6),
            Text(mode, style: sans(13, weight: 700, color: c.ink2)),
            const Spacer(),
            if (range != null)
              Text(
                range,
                style: sans(
                  14,
                  weight: 800,
                  color: c.ink,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
          ],
        ),
        const SizedBox(height: 10),
        FilledButton(
          key: const Key('post-job'),
          onPressed:
              (_busy ||
                  _serviceSlug == null ||
                  (_useSavedAddress && _addressId == null))
              ? null
              : _post,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
          child: _busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white,
                  ),
                )
              : Text(S.postTheJob(lang)),
        ),
      ],
    );
  }

  /// A listed task picked (from the grid or the full list): straight to
  /// review with its usual time and price filled in.
  void _usePicked((Service, ServiceTask) picked, Lang lang) {
    final (service, task) = picked;
    setState(() {
      _serviceSlug = service.slug;
      _task.text = task.name(lang == Lang.sw);
      _duration.text = task.typicalDuration;
      _budgetMin.text = amountOnly(task.priceMin);
      _budgetMax.text = amountOnly(task.priceMax);
      _description.text = lang == Lang.sw
          ? '${task.nameSw} — ${service.nameSw}.'
          : '${task.nameEn} — ${service.nameEn}.';
      _assist = null;
      _error = null;
      _reviewStep = true;
    });
  }

  Widget _describe(Lang lang) {
    final c = context.kazi;
    final services =
        ref.watch(servicesProvider).valueOrNull ?? const <Service>[];
    final withTasks = services.where((s) => s.tasks.isNotEmpty).toList();
    // Seven trades and "More": two tidy rows of four on any phone.
    final shown = withTasks.take(7).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: KaziPill(
            S.kaziAssist(lang).toUpperCase(),
            icon: Icons.auto_awesome_rounded,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          S.createTitle(lang),
          style: display(28, weight: 700, color: c.ink),
        ),
        const SizedBox(height: 6),
        Text(S.createBody(lang), style: sans(14.5, color: c.ink2, height: 1.5)),
        const SizedBox(height: 16),
        TextField(
          key: const Key('job-description'),
          controller: _description,
          minLines: 4,
          maxLines: 6,
          maxLength: 1000,
          textCapitalization: TextCapitalization.sentences,
          style: sans(15.5, color: c.ink, height: 1.55),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          decoration: InputDecoration(
            hintText: S.createHint(lang),
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        // Out to the screen edge, like every chip row in the app.
        SizedBox(
          height: 38,
          child: LayoutBuilder(
            builder: (context, box) => OverflowBox(
              maxWidth: box.maxWidth + 40,
              child: SizedBox(
                width: box.maxWidth + 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  children: [
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Text(
                          const TP('Try:', 'Jaribu:')(lang),
                          style: sans(12.5, weight: 700, color: c.ink3),
                        ),
                      ),
                    ),
                    for (final (label, text) in _examples)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: KaziChip(
                          label: label(lang),
                          selected: _description.text == text,
                          onTap: () => setState(() {
                            _description.text = text;
                            _error = null;
                          }),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_error != null) ...[const SizedBox(height: 12), ErrorNote(_error!)],
        const SizedBox(height: 26),
        Text(
          const TP('Or choose a service', 'Au chagua huduma')(lang),
          style: display(17, weight: 700, color: c.ink),
        ),
        const SizedBox(height: 4),
        Text(
          const TP(
            'Pick the job from a list — the usual time and price fill in.',
            'Chagua kazi kwenye orodha — muda na bei ya kawaida vitajazwa.',
          )(lang),
          style: sans(13, color: c.ink3, height: 1.45),
        ),
        const SizedBox(height: 14),
        if (shown.isEmpty)
          const LoadingBlock(height: 170)
        else
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.82,
            children: [
              for (final svc in shown)
                _ServicePick(
                  key: Key('pick-${svc.slug}'),
                  label: svc.name(lang == Lang.sw),
                  icon: serviceIcon(svc.slug),
                  onTap: () async {
                    final picked = await _pickTask(context, [svc], lang);
                    if (picked != null) _usePicked(picked, lang);
                  },
                ),
              _ServicePick(
                key: const Key('pick-more'),
                label: const TP('More', 'Zaidi')(lang),
                icon: Icons.apps_rounded,
                muted: true,
                onTap: () async {
                  final picked = await _pickTask(context, services, lang);
                  if (picked != null) _usePicked(picked, lang);
                },
              ),
            ],
          ),
        const SizedBox(height: 20),
        // Several people at once — 12 cleaners, or painters and movers.
        KaziCard(
          key: const Key('team-request-entry'),
          onTap: () => context.push('/team-requests/new'),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: c.brandSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.groups_rounded, color: c.brand),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      const TP(
                        'Need several people?',
                        'Unahitaji watu kadhaa?',
                      )(lang),
                      style: sans(15, weight: 800, color: c.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      const TP(
                        'Request a team — the same task or different ones.',
                        'Omba timu — kazi moja au tofauti.',
                      )(lang),
                      style: sans(12.5, color: c.ink3),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: c.ink3),
            ],
          ),
        ),
      ],
    );
  }

  Widget _review(Lang lang, AsyncValue<List<Address>> addresses) {
    final c = context.kazi;
    final services =
        ref.watch(servicesProvider).valueOrNull ?? const <Service>[];
    final rows = addresses.valueOrNull ?? const <Address>[];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (_assist != null) ...[
          KaziCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: c.brandSoft,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(17),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        size: 14,
                        color: c.brand,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          S.assistReadThisAs(lang).toUpperCase(),
                          style: sans(
                            11,
                            weight: 800,
                            color: c.brand,
                          ).copyWith(letterSpacing: 0.7),
                        ),
                      ),
                      if (_assist!.source == 'heuristic')
                        Text(
                          S.offlineEstimate(lang),
                          style: sans(10, weight: 700, color: c.ink3),
                        ),
                    ],
                  ),
                ),
                if (_assist!.notes.isNotEmpty)
                  Container(
                    width: double.infinity,
                    color: c.accentSoft,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final note in _assist!.notes)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '· $note',
                              style: sans(
                                13,
                                weight: 500,
                                color: c.accentInk,
                                height: 1.5,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 22),
        ],

        _Section(
          icon: Icons.edit_note_rounded,
          title: const TP('The job', 'Kazi')(lang),
        ),
        _label(S.task(lang)),
        TextField(
          key: const Key('job-task'),
          controller: _task,
          textCapitalization: TextCapitalization.sentences,
          style: sans(15, color: c.ink),
        ),
        const SizedBox(height: 14),
        _label(S.category(lang)),
        _PickerField(
          value:
              services
                  .where((s) => s.slug == _serviceSlug)
                  .map((s) => s.name(lang == Lang.sw))
                  .firstOrNull ??
              const TP('Choose a service', 'Chagua huduma')(lang),
          icon: _serviceSlug == null
              ? Icons.category_outlined
              : serviceIcon(_serviceSlug!),
          onTap: () async {
            final picked = await _pickService(
              context,
              services,
              lang,
              _serviceSlug,
            );
            if (picked != null) setState(() => _serviceSlug = picked);
          },
        ),
        const SizedBox(height: 14),
        _label(S.duration(lang)),
        TextField(
          controller: _duration,
          style: sans(15, color: c.ink),
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.schedule_rounded, size: 20),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final d in _durations)
              KaziChip(
                label: d(lang),
                selected: _duration.text.trim() == d(lang),
                onTap: () => setState(() => _duration.text = d(lang)),
              ),
          ],
        ),

        const SizedBox(height: 28),
        _Section(
          icon: Icons.photo_camera_outlined,
          title: S.addPhotos(lang),
          note: const TP('Optional', 'Si lazima')(lang),
        ),
        MediaPicker(
          kind: 'job_photo',
          value: _photos,
          onChanged: (next) => setState(() => _photos = next),
          label: S.photo(lang),
          hint: S.photosHint(lang),
        ),

        const SizedBox(height: 28),
        _Section(
          icon: Icons.payments_outlined,
          title: const TP('Your budget', 'Bajeti yako')(lang),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _MoneyField(
                key: const Key('budget-min'),
                label: S.budgetFrom(lang),
                controller: _budgetMin,
                onChanged: () => setState(() {}),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 44, 10, 0),
              child: Text('–', style: sans(18, weight: 700, color: c.ink3)),
            ),
            Expanded(
              child: _MoneyField(
                key: const Key('budget-max'),
                label: S.budgetTo(lang),
                controller: _budgetMax,
                onChanged: () => setState(() {}),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          _assist != null
              ? TP(
                  'Suggested for this job: ${tsh(_assist!.priceMin)} – ${amountOnly(_assist!.priceMax)}.',
                  'Inapendekezwa kwa kazi hii: ${tsh(_assist!.priceMin)} – ${amountOnly(_assist!.priceMax)}.',
                )(lang)
              : const TP(
                  'Workers offer prices within this range.',
                  'Mafundi watatoa bei ndani ya kiwango hiki.',
                )(lang),
          style: sans(12.5, color: c.ink3, height: 1.45),
        ),

        const SizedBox(height: 28),
        _Section(icon: Icons.place_outlined, title: S.location(lang)),
        _LocationField(
          useSaved: _useSavedAddress,
          addresses: rows,
          addressId: _addressId,
          onUseCurrent: () => setState(() => _useSavedAddress = false),
          onUseSaved: (id) => setState(() {
            _useSavedAddress = true;
            _addressId = id;
          }),
        ),

        const SizedBox(height: 28),
        _Section(icon: Icons.handshake_outlined, title: S.howHire(lang)),
        _ModeTile(
          selected: _mode == 'bid',
          title: S.takeBids(lang),
          body: S.takeBidsBody(lang),
          icon: Icons.bar_chart_rounded,
          onTap: () => setState(() => _mode = 'bid'),
        ),
        const SizedBox(height: 10),
        _ModeTile(
          selected: _mode == 'instant',
          title: S.instantJob(lang),
          body: S.instantJobBody(lang),
          icon: Icons.bolt_rounded,
          onTap: () => setState(() => _mode = 'instant'),
        ),

        if (_error != null) ...[const SizedBox(height: 16), ErrorNote(_error!)],
      ],
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: sans(13, weight: 700, color: context.kazi.ink)),
  );
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({
    required this.selected,
    required this.title,
    required this.body,
    required this.icon,
    required this.onTap,
  });

  final bool selected;
  final String title;
  final String body;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return KaziCard(
      active: selected,
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, size: 20, color: selected ? c.brand : c.ink2),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: sans(
                    14.5,
                    weight: 700,
                    color: selected ? c.brand : c.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(body, style: sans(12.5, color: c.ink2)),
              ],
            ),
          ),
          Icon(
            selected
                ? Icons.radio_button_checked_rounded
                : Icons.radio_button_off_rounded,
            color: selected ? c.brand : c.line,
          ),
        ],
      ),
    );
  }
}

/// Where the job is.
///
/// Fills itself from the phone's position and names it, the way a ride-hailing
/// app fills in a pickup point. A saved address is offered as an alternative,
/// not as the thing the customer has to set up first.
class _LocationField extends ConsumerWidget {
  const _LocationField({
    required this.useSaved,
    required this.addresses,
    required this.addressId,
    required this.onUseCurrent,
    required this.onUseSaved,
  });

  final bool useSaved;
  final List<Address> addresses;
  final String? addressId;
  final VoidCallback onUseCurrent;
  final ValueChanged<String> onUseSaved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final place = ref.watch(currentPlaceProvider);
    final source = ref.watch(customerLocationProvider).valueOrNull?.source;

    if (useSaved) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.line),
            ),
            child: Column(
              children: [
                for (var i = 0; i < addresses.length; i++)
                  InkWell(
                    onTap: () => onUseSaved(addresses[i].id),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        border: i < addresses.length - 1
                            ? Border(bottom: BorderSide(color: c.line))
                            : null,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            addresses[i].id == addressId
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            size: 20,
                            color: addresses[i].id == addressId
                                ? c.brand
                                : c.line,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  addresses[i].label,
                                  style: sans(14, weight: 700, color: c.ink),
                                ),
                                Text(
                                  addresses[i].line1,
                                  style: sans(12.5, color: c.ink2),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          TextButton(
            onPressed: onUseCurrent,
            child: Text(
              const TP('Use my current location', 'Tumia eneo langu la sasa')(
                lang,
              ),
              style: sans(13, weight: 700, color: c.brand),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.line),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.brandSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.my_location_rounded,
                  size: 19,
                  color: c.brand,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: place.when(
                  loading: () => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        const TP(
                          'Finding your location…',
                          'Tunatafuta eneo lako…',
                        )(lang),
                        style: sans(14.5, weight: 700, color: c.ink),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: 3,
                        width: 120,
                        child: LinearProgressIndicator(
                          backgroundColor: c.surface2,
                          valueColor: AlwaysStoppedAnimation(c.brand),
                        ),
                      ),
                    ],
                  ),
                  error: (_, __) => Text(
                    const TP('Location unavailable', 'Eneo halipatikani')(lang),
                    style: sans(14, weight: 600, color: c.danger),
                  ),
                  data: (p) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.label,
                        style: sans(14.5, weight: 700, color: c.ink),
                      ),
                      const SizedBox(height: 2),
                      Text(switch (source) {
                        LocationSource.device => const TP(
                          "From your phone's location",
                          'Kutoka eneo la simu yako',
                        )(lang),
                        LocationSource.savedAddress => const TP(
                          'From a saved address',
                          'Kutoka anwani iliyohifadhiwa',
                        )(lang),
                        _ => const TP(
                          'Approximate — Dar es Salaam',
                          'Takribani — Dar es Salaam',
                        )(lang),
                      }, style: sans(12, color: c.ink3)),
                    ],
                  ),
                ),
              ),
              IconButton(
                onPressed: () {
                  ref.invalidate(customerLocationProvider);
                  ref.invalidate(currentPlaceProvider);
                },
                icon: Icon(Icons.refresh_rounded, size: 19, color: c.ink3),
                tooltip: const TP('Refresh', 'Onyesha upya')(lang),
              ),
            ],
          ),
        ),
        // Already on a saved address, the offer is just noise.
        if (addresses.isNotEmpty && source != LocationSource.savedAddress)
          TextButton(
            // Flush with the card above instead of indented by the button's
            // own padding; the 44dp height keeps it easy to hit.
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              minimumSize: const Size(0, 44),
            ),
            onPressed: () => onUseSaved(
              addresses
                  .firstWhere((a) => a.isDefault, orElse: () => addresses.first)
                  .id,
            ),
            child: Text(
              const TP(
                'Use a saved address instead',
                'Tumia anwani iliyohifadhiwa',
              )(lang),
              style: sans(13, weight: 700, color: c.brand),
            ),
          ),
      ],
    );
  }
}

/// A field that opens a picker rather than a system dropdown. The platform
/// dropdown menu ignores the app's surfaces and radii, which looked out of
/// place next to everything else.
class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.value,
    required this.icon,
    required this.onTap,
  });

  final String value;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.line),
        ),
        child: Row(
          children: [
            Icon(icon, size: 19, color: c.ink3),
            const SizedBox(width: 12),
            Expanded(
              child: Text(value, style: sans(15, weight: 600, color: c.ink)),
            ),
            Icon(Icons.expand_more_rounded, size: 20, color: c.ink3),
          ],
        ),
      ),
    );
  }
}

/// Service picker, as a sheet the app controls end to end.
Future<String?> _pickService(
  BuildContext context,
  List<Service> services,
  Lang lang,
  String? current,
) {
  final c = context.kazi;
  return showModalBottomSheet<String>(
    // Over the whole app, so the tab bar never covers it.
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      expand: false,
      // Material, not a coloured box, so the rows' press highlight shows.
      builder: (_, controller) => Material(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            const SizedBox(height: 12),
            // The same grabber as every other sheet.
            Container(
              width: 36,
              height: 5,
              decoration: BoxDecoration(
                color: c.ink3.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  const TP('Choose a service', 'Chagua huduma')(lang),
                  style: display(20, weight: 700, color: c.ink),
                ),
              ),
            ),
            Expanded(
              child: ListView.separated(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                itemCount: services.length,
                separatorBuilder: (_, __) =>
                    Divider(height: 1, thickness: 1, color: c.line, indent: 60),
                itemBuilder: (_, i) {
                  final service = services[i];
                  final selected = service.slug == current;
                  return ListTile(
                    onTap: () => Navigator.of(sheetContext).pop(service.slug),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    leading: Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected ? c.brand : c.surface2,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        selected
                            ? Icons.check_rounded
                            : Icons.handyman_outlined,
                        size: 18,
                        color: selected ? c.brandInk : c.ink2,
                      ),
                    ),
                    title: Text(
                      service.name(lang == Lang.sw),
                      style: sans(
                        15,
                        weight: selected ? 700 : 600,
                        color: selected ? c.brand : c.ink,
                      ),
                    ),
                    subtitle: Text(
                      '${service.tasks.length} ${const TP('tasks', 'kazi')(lang)}',
                      style: sans(12.5, color: c.ink3),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Task picker: every service with its common jobs, grouped, with the typical
/// time and price shown so the choice is informed.
Future<(Service, ServiceTask)?> _pickTask(
  BuildContext context,
  List<Service> services,
  Lang lang,
) {
  final c = context.kazi;
  final withTasks = services.where((s) => s.tasks.isNotEmpty).toList();

  return showModalBottomSheet<(Service, ServiceTask)>(
    // Over the whole app, so the tab bar never covers it.
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => DraggableScrollableSheet(
      initialChildSize: 0.8,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      // Material, not a coloured box, so the rows' press highlight shows.
      builder: (_, controller) => Material(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            const SizedBox(height: 12),
            // The same grabber as every other sheet.
            Container(
              width: 36,
              height: 5,
              decoration: BoxDecoration(
                color: c.ink3.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  const TP('What needs doing?', 'Unahitaji kufanywa nini?')(
                    lang,
                  ),
                  style: display(20, weight: 700, color: c.ink),
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                itemCount: withTasks.length,
                itemBuilder: (_, i) {
                  final service = withTasks[i];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(0, 18, 0, 10),
                        child: Text(
                          service.name(lang == Lang.sw).toUpperCase(),
                          style: sans(
                            11.5,
                            weight: 800,
                            color: c.ink3,
                          ).copyWith(letterSpacing: 0.9),
                        ),
                      ),
                      Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: c.line),
                        ),
                        child: Column(
                          children: [
                            for (var t = 0; t < service.tasks.length; t++)
                              InkWell(
                                onTap: () => Navigator.of(
                                  sheetContext,
                                ).pop((service, service.tasks[t])),
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    border: t < service.tasks.length - 1
                                        ? Border(
                                            bottom: BorderSide(color: c.line),
                                          )
                                        : null,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              service.tasks[t].name(
                                                lang == Lang.sw,
                                              ),
                                              style: sans(
                                                14.5,
                                                weight: 700,
                                                color: c.ink,
                                              ),
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              '${service.tasks[t].typicalDuration} · '
                                              '${tsh(service.tasks[t].priceMin)}–'
                                              '${amountOnly(service.tasks[t].priceMax)}',
                                              style: sans(12.5, color: c.ink3),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Icon(
                                        Icons.chevron_right_rounded,
                                        size: 20,
                                        color: c.ink3,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Where we are in posting: two short steps, not one endless form.
class _StepBar extends StatelessWidget {
  const _StepBar({required this.step, required this.lang});

  final int step;
  final Lang lang;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final name = step == 1
        ? const TP('Describe', 'Eleza')(lang)
        : const TP('Review', 'Angalia')(lang);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            TP('Step $step of 2 · $name', 'Hatua $step kati ya 2 · $name')(
              lang,
            ),
            style: sans(12.5, weight: 700, color: c.ink3),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 1; i <= 2; i++) ...[
                if (i > 1) const SizedBox(width: 6),
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    height: 4,
                    decoration: BoxDecoration(
                      color: i <= step ? c.brand : c.line,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// The strip the main button lives in, pinned under the form.
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
        child: child,
      ),
    );
  }
}

/// A heading for one part of the review: an icon, a title, maybe "Optional".
class _Section extends StatelessWidget {
  const _Section({required this.icon, required this.title, this.note});

  final IconData icon;
  final String title;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: c.brandSoft,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 17, color: c.brand),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(title, style: display(17, weight: 700, color: c.ink)),
          ),
          if (note != null)
            Text(note!, style: sans(12.5, weight: 600, color: c.ink3)),
        ],
      ),
    );
  }
}

/// One trade in the "choose a service" grid.
class _ServicePick extends StatelessWidget {
  const _ServicePick({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.muted = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(6, 12, 6, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.line),
          ),
          child: Column(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: muted ? c.surface2 : c.brandSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 21, color: muted ? c.ink2 : c.brand),
              ),
              const Spacer(),
              Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: sans(11.5, weight: 700, color: c.ink, height: 1.2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A shilling amount: "TSh" in front, grouped as it is typed.
class _MoneyField extends StatelessWidget {
  const _MoneyField({
    super.key,
    required this.label,
    required this.controller,
    required this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(label, style: sans(13, weight: 700, color: c.ink)),
        ),
        TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          inputFormatters: [_GroupedDigits()],
          onChanged: (_) => onChanged(),
          style: sans(
            16,
            weight: 700,
            color: c.ink,
          ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          decoration: InputDecoration(
            prefixText: 'TSh ',
            prefixStyle: sans(14, weight: 700, color: c.ink3),
          ),
        ),
      ],
    );
  }
}

/// Keeps digits only and shows them grouped: 25000 → 25,000.
class _GroupedDigits extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return const TextEditingValue();
    final capped = digits.length > 9 ? digits.substring(0, 9) : digits;
    final text = amountOnly(int.parse(capped));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
