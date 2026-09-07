import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatting.dart';
import '../../core/i18n.dart';
import '../../core/location.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

const _examples = [
  (TP('Cut the grass', 'Kata nyasi'), 'I need someone to cut the grass around my house.'),
  (TP('Fix a leaking tap', 'Rekebisha bomba'), 'Bomba la jikoni linavuja maji, nahitaji fundi leo.'),
  (
    TP('Move furniture', 'Hamisha samani'),
    'Move a fridge, a sofa and six boxes from Mikocheni to Kinondoni.'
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
  final _budgetMin = TextEditingController(text: '15000');
  final _budgetMax = TextEditingController(text: '25000');

  bool _reviewStep = false;
  bool _busy = false;
  String? _error;
  AssistResult? _assist;
  String? _serviceSlug;
  String? _addressId;
  bool _useSavedAddress = false;
  String _mode = 'bid';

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
      final result = await ref.read(apiProvider).assist(_description.text.trim());
      final services = ref.read(servicesProvider).valueOrNull ?? const <Service>[];
      final match = services.where(
        (s) => s.nameEn.toLowerCase() == result.category.toLowerCase(),
      );
      setState(() {
        _assist = result;
        _task.text = result.task;
        _duration.text = result.duration;
        _budgetMin.text = '${result.priceMin}';
        _budgetMax.text = '${result.priceMax}';
        _serviceSlug = match.isNotEmpty ? match.first.slug : services.firstOrNull?.slug;
        _reviewStep = true;
      });
    } on ApiException {
      setState(() => _error = S.assistUnavailable(lang));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _post() async {
    final place = ref.read(currentPlaceProvider).valueOrNull;
    if (!_useSavedAddress && place == null) {
      setState(() => _error = const TP(
            'Still finding your location — try again in a moment.',
            'Bado tunatafuta eneo lako — jaribu tena punde.',
          )(ref.read(langProvider)));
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
        'budget_min': int.tryParse(_budgetMin.text) ?? 0,
        'budget_max': int.tryParse(_budgetMax.text) ?? 0,
        if (_useSavedAddress && _addressId != null)
          'address_id': _addressId
        else ...{
          'lat': place?.lat,
          'lng': place?.lng,
          'address_label': place?.label,
        },
        'mode': _mode,
        'scheduled_for':
            DateTime.now().toUtc().add(const Duration(hours: 3)).toIso8601String(),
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
        title: Text(_reviewStep ? S.reviewTitle(lang) : S.newJob(lang)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () =>
              _reviewStep ? setState(() => _reviewStep = false) : context.pop(),
        ),
      ),
      body: SafeArea(
        child: _reviewStep ? _review(lang, addresses) : _describe(lang),
      ),
    );
  }

  Widget _describe(Lang lang) {
    final c = context.kazi;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        KaziPill(S.kaziAssist(lang).toUpperCase(), icon: Icons.auto_awesome_rounded),
        const SizedBox(height: 14),
        Text(S.createTitle(lang), style: display(26, weight: 700, color: c.ink)),
        const SizedBox(height: 8),
        Text(S.createBody(lang), style: sans(14.5, color: c.ink2, height: 1.6)),
        const SizedBox(height: 18),
        // Most people want a job that is already on the list; picking it is
        // faster and more accurate than describing it.
        _PickerField(
          value: const TP('Pick from the list', 'Chagua kutoka orodha')(lang),
          icon: Icons.list_alt_rounded,
          onTap: () async {
            final services = ref.read(servicesProvider).valueOrNull ?? const <Service>[];
            final picked = await _pickTask(context, services, lang);
            if (picked == null) return;
            final (service, task) = picked;
            setState(() {
              _serviceSlug = service.slug;
              _task.text = task.name(lang == Lang.sw);
              _duration.text = task.typicalDuration;
              _budgetMin.text = '${task.priceMin}';
              _budgetMax.text = '${task.priceMax}';
              _description.text = lang == Lang.sw
                  ? '${task.nameSw} — ${service.nameSw}.'
                  : '${task.nameEn} — ${service.nameEn}.';
              _assist = null;
              _reviewStep = true;
            });
          },
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: Divider(color: c.line)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                const TP('or describe it', 'au ieleze')(lang),
                style: sans(12, weight: 600, color: c.ink3),
              ),
            ),
            Expanded(child: Divider(color: c.line)),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _description,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          style: sans(15, color: c.ink, height: 1.6),
          decoration: InputDecoration(hintText: S.createHint(lang)),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final (label, text) in _examples)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: OutlinedButton(
                    onPressed: () => setState(() => _description.text = text),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                    ),
                    child: Text(label(lang), style: sans(12.5, weight: 600, color: c.ink2)),
                  ),
                ),
            ],
          ),
        ),
        if (_error != null) ErrorNote(_error!),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: _busy ? null : _analyse,
          child: _busy
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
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
        const SizedBox(height: 10),
        Text(
          S.changeLater(lang),
          textAlign: TextAlign.center,
          style: sans(12, color: c.ink3),
        ),
      ],
    );
  }

  Widget _review(Lang lang, AsyncValue<List<Address>> addresses) {
    final c = context.kazi;
    final services = ref.watch(servicesProvider).valueOrNull ?? const <Service>[];
    final rows = addresses.valueOrNull ?? const <Address>[];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        if (_assist != null) ...[
          KaziCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: c.brandSoft,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(17)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.auto_awesome_rounded, size: 14, color: c.brand),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          S.assistReadThisAs(lang).toUpperCase(),
                          style: sans(11, weight: 800, color: c.brand)
                              .copyWith(letterSpacing: 0.7),
                        ),
                      ),
                      if (_assist!.source == 'heuristic')
                        Text(S.offlineEstimate(lang), style: sans(10, weight: 700, color: c.ink3)),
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
                              style: sans(13, weight: 500, color: c.accentInk, height: 1.5),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],

        _label(S.task(lang)),
        TextField(controller: _task, style: sans(15, color: c.ink)),
        const SizedBox(height: 14),

        _label(S.category(lang)),
        _PickerField(
          value: services
                  .where((s) => s.slug == _serviceSlug)
                  .map((s) => s.name(lang == Lang.sw))
                  .firstOrNull ??
              const TP('Choose a service', 'Chagua huduma')(lang),
          icon: Icons.category_outlined,
          onTap: () async {
            final picked = await _pickService(context, services, lang, _serviceSlug);
            if (picked != null) setState(() => _serviceSlug = picked);
          },
        ),
        const SizedBox(height: 14),

        _label(S.duration(lang)),
        TextField(controller: _duration, style: sans(15, color: c.ink)),
        const SizedBox(height: 14),

        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _label(S.budgetFrom(lang)),
                  TextField(
                    controller: _budgetMin,
                    keyboardType: TextInputType.number,
                    style: sans(15, color: c.ink),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _label(S.budgetTo(lang)),
                  TextField(
                    controller: _budgetMax,
                    keyboardType: TextInputType.number,
                    style: sans(15, color: c.ink),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        _label(S.location(lang)),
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
        const SizedBox(height: 20),

        Text(S.howHire(lang), style: display(16, weight: 700, color: c.ink)),
        const SizedBox(height: 10),
        _ModeTile(
          selected: _mode == 'instant',
          title: S.instantJob(lang),
          body: S.instantJobBody(lang),
          icon: Icons.bolt_rounded,
          onTap: () => setState(() => _mode = 'instant'),
        ),
        const SizedBox(height: 10),
        _ModeTile(
          selected: _mode == 'bid',
          title: S.takeBids(lang),
          body: S.takeBidsBody(lang),
          icon: Icons.bar_chart_rounded,
          onTap: () => setState(() => _mode = 'bid'),
        ),

        if (_error != null) ErrorNote(_error!),
        const SizedBox(height: 20),

        FilledButton(
          onPressed: (_busy ||
                  _serviceSlug == null ||
                  (_useSavedAddress && _addressId == null))
              ? null
              : _post,
          child: Text(S.postTheJob(lang)),
        ),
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
                  style: sans(14.5, weight: 700, color: selected ? c.brand : c.ink),
                ),
                const SizedBox(height: 2),
                Text(body, style: sans(12.5, color: c.ink2)),
              ],
            ),
          ),
          Icon(
            selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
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
                            color: addresses[i].id == addressId ? c.brand : c.line,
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
              const TP('Use my current location', 'Tumia eneo langu la sasa')(lang),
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
                decoration: BoxDecoration(color: c.brandSoft, shape: BoxShape.circle),
                child: Icon(Icons.my_location_rounded, size: 19, color: c.brand),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: place.when(
                  loading: () => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        const TP('Finding your location…', 'Tunatafuta eneo lako…')(lang),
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
                      Text(p.label, style: sans(14.5, weight: 700, color: c.ink)),
                      const SizedBox(height: 2),
                      Text(
                        switch (source) {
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
                        },
                        style: sans(12, color: c.ink3),
                      ),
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
        if (addresses.isNotEmpty)
          TextButton(
            onPressed: () => onUseSaved(
              addresses.firstWhere((a) => a.isDefault, orElse: () => addresses.first).id,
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
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      expand: false,
      builder: (_, controller) => Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: c.line,
                borderRadius: BorderRadius.circular(2),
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
                separatorBuilder: (_, __) => Divider(
                  height: 1,
                  thickness: 1,
                  color: c.line,
                  indent: 60,
                ),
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
                        selected ? Icons.check_rounded : Icons.handyman_outlined,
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
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => DraggableScrollableSheet(
      initialChildSize: 0.8,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (_, controller) => Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: c.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  const TP('What needs doing?', 'Unahitaji kufanywa nini?')(lang),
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
                          style: sans(11.5, weight: 800, color: c.ink3)
                              .copyWith(letterSpacing: 0.9),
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
                                onTap: () => Navigator.of(sheetContext)
                                    .pop((service, service.tasks[t])),
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    border: t < service.tasks.length - 1
                                        ? Border(bottom: BorderSide(color: c.line))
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
                                              service.tasks[t].name(lang == Lang.sw),
                                              style: sans(14.5,
                                                  weight: 700, color: c.ink),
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
                                      Icon(Icons.chevron_right_rounded,
                                          size: 20, color: c.ink3),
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
