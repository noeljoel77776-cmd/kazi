import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/i18n.dart';
import '../core/theme.dart';
import '../data/api_client.dart';
import '../state/providers.dart';
import 'common.dart';

const _categories = <(String, TP)>[
  ('no_show', TP('They did not turn up', 'Hakufika')),
  ('quality', TP('The work was not done properly', 'Kazi haikufanyika vizuri')),
  ('behaviour', TP('Rude or unsafe behaviour', 'Tabia mbaya au hatari')),
  ('payment', TP('Asked for money off the platform', 'Aliomba pesa nje ya jukwaa')),
  ('identity', TP('Not the person on the profile', 'Si mtu wa kwenye wasifu')),
  ('other', TP('Something else', 'Jambo lingine')),
];

/// Opens the report sheet. Returns true once a report has been sent.
Future<bool> showReportSheet(
  BuildContext context, {
  required String subjectId,
  required String subjectName,
  String? jobId,
}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ReportSheet(
      subjectId: subjectId,
      subjectName: subjectName,
      jobId: jobId,
    ),
  );
  return sent ?? false;
}

class _ReportSheet extends ConsumerStatefulWidget {
  const _ReportSheet({
    required this.subjectId,
    required this.subjectName,
    this.jobId,
  });

  final String subjectId;
  final String subjectName;
  final String? jobId;

  @override
  ConsumerState<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<_ReportSheet> {
  final _body = TextEditingController();
  String? _category;
  bool _busy = false;
  bool _done = false;
  String? _error;

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_category == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiProvider).report(
            subjectId: widget.subjectId,
            jobId: widget.jobId,
            category: _category!,
            body: _body.text.trim(),
          );
      setState(() => _done = true);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (_, controller) => Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(KaziRadius.sheet),
          ),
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
            Expanded(
              child: _done
                  ? _Sent(onClose: () => Navigator.of(context).pop(true))
                  : ListView(
                      controller: controller,
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
                      children: [
                        Text(
                          TP('Report ${widget.subjectName}',
                              'Ripoti ${widget.subjectName}')(lang),
                          style: display(24, weight: 700, color: c.ink),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          const TP(
                            'This goes to a person on the trust and safety team. '
                            'Nothing happens to them automatically.',
                            'Hii huenda kwa mtu wa timu ya usalama. Hakuna '
                            'kinachomtokea kiotomatiki.',
                          )(lang),
                          style: sans(13.5, color: c.ink2, height: 1.6),
                        ),
                        const SizedBox(height: 22),
                        Text(
                          const TP('What happened?', 'Nini kilitokea?')(lang)
                              .toUpperCase(),
                          style: sans(11.5, weight: 800, color: c.ink3)
                              .copyWith(letterSpacing: 0.9),
                        ),
                        const SizedBox(height: 10),
                        for (final (key, label) in _categories)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: InkWell(
                              onTap: () => setState(() => _category = key),
                              borderRadius:
                                  BorderRadius.circular(KaziRadius.field),
                              child: Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: _category == key ? c.brandSoft : c.surface,
                                  borderRadius:
                                      BorderRadius.circular(KaziRadius.field),
                                  border: Border.all(
                                    color: _category == key ? c.brand : c.line,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      _category == key
                                          ? Icons.radio_button_checked_rounded
                                          : Icons.radio_button_off_rounded,
                                      size: 20,
                                      color: _category == key ? c.brand : c.line,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        label(lang),
                                        style: sans(
                                          14,
                                          weight: 600,
                                          color: _category == key ? c.brand : c.ink,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _body,
                          maxLines: 4,
                          style: sans(14.5, color: c.ink, height: 1.6),
                          decoration: InputDecoration(
                            hintText: const TP(
                              'What happened, and when?',
                              'Nini kilitokea, na lini?',
                            )(lang),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        if (_error != null) ErrorNote(_error!),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _busy ||
                                  _category == null ||
                                  _body.text.trim().length < 5
                              ? null
                              : _submit,
                          style: FilledButton.styleFrom(
                            backgroundColor: c.danger,
                            foregroundColor: Colors.white,
                          ),
                          child: Text(
                            const TP('Send report', 'Tuma ripoti')(lang),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(false),
                          child: Text(const TP('Cancel', 'Ghairi')(lang)),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Sent extends ConsumerWidget {
  const _Sent({required this.onClose});
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.successSoft, shape: BoxShape.circle),
            child: Icon(Icons.check_rounded, size: 28, color: c.success),
          ),
          const SizedBox(height: 20),
          Text(
            const TP('Report sent', 'Ripoti imetumwa')(lang),
            style: display(24, weight: 700, color: c.ink),
          ),
          const SizedBox(height: 10),
          Text(
            const TP(
              'An agent will review it and get in touch if they need more from '
              'you. Your name is not shown to them.',
              'Afisa atakagua na atakutafuta akihitaji zaidi. Jina lako '
              'halionyeshwi kwake.',
            )(lang),
            textAlign: TextAlign.center,
            style: sans(14, color: c.ink2, height: 1.6),
          ),
          const SizedBox(height: 28),
          FilledButton(
            onPressed: onClose,
            child: Text(const TP('Done', 'Sawa')(lang)),
          ),
        ],
      ),
    );
  }
}
