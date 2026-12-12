import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

/// Asks why, then cancels — the way ride-hailing apps do it.
///
/// One tap on a listed reason (the API supplies the list for this person's
/// side of the job, in both languages); "Something else" opens a box that
/// must be filled. Returns true once the job is cancelled.
Future<bool> showCancelSheet(
  BuildContext context,
  WidgetRef ref,
  String jobId,
) async {
  final done = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _CancelSheet(jobId: jobId),
  );
  return done ?? false;
}

class _CancelSheet extends ConsumerStatefulWidget {
  const _CancelSheet({required this.jobId});

  final String jobId;

  @override
  ConsumerState<_CancelSheet> createState() => _CancelSheetState();
}

class _CancelSheetState extends ConsumerState<_CancelSheet> {
  late final Future<List<CancelReason>> _reasons = ref
      .read(apiProvider)
      .cancelReasons(widget.jobId);
  final _note = TextEditingController();
  CancelReason? _picked;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  bool get _ready =>
      _picked != null &&
      (!_picked!.needsNote || _note.text.trim().length >= 3) &&
      !_busy;

  Future<void> _cancel() async {
    final reason = _picked;
    if (reason == null) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(apiProvider)
          .cancelJob(widget.jobId, reason.code, note: _note.text.trim());
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final sw = lang == Lang.sw;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: FutureBuilder<List<CancelReason>>(
        future: _reasons,
        builder: (context, snap) {
          if (snap.hasError) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: ErrorNote('${snap.error}'),
            );
          }
          final reasons = snap.data;
          if (reasons == null) {
            return const Padding(
              padding: EdgeInsets.only(bottom: 20),
              child: LoadingBlock(height: 220),
            );
          }
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  const TP('Why are you cancelling?', 'Kwa nini unasitisha?')(
                    lang,
                  ),
                  style: display(21, weight: 700, color: c.ink),
                ),
                const SizedBox(height: 4),
                Text(
                  const TP(
                    'The other person sees your reason.',
                    'Mwenzako ataona sababu yako.',
                  )(lang),
                  style: sans(13.5, color: c.ink2),
                ),
                const SizedBox(height: 14),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(KaziRadius.card),
                    border: Border.all(color: c.line),
                  ),
                  child: Column(
                    children: [
                      for (final (i, r) in reasons.indexed) ...[
                        if (i > 0) Divider(height: 1, color: c.line),
                        _ReasonRow(
                          key: Key('cancel-reason-${r.code}'),
                          label: sw ? r.labelSw : r.labelEn,
                          selected: _picked?.code == r.code,
                          onTap: _busy
                              ? null
                              : () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _picked = r);
                                },
                        ),
                      ],
                    ],
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: _picked?.needsNote ?? false
                      ? Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: TextField(
                            key: const Key('cancel-note'),
                            controller: _note,
                            autofocus: true,
                            maxLength: 300,
                            minLines: 2,
                            maxLines: 4,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              hintText: const TP(
                                'Tell them what happened',
                                'Waeleze kilichotokea',
                              )(lang),
                            ),
                          ),
                        )
                      : const SizedBox(width: double.infinity),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  ErrorNote(_error!),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('confirm-cancel'),
                  onPressed: _ready ? _cancel : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: c.danger,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: _busy
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                          ),
                        )
                      : Text(S.cancelJob(lang)),
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => Navigator.of(context).pop(false),
                  style: TextButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                  ),
                  child: Text(
                    const TP('Keep the job', 'Endelea na kazi')(lang),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ReasonRow extends StatelessWidget {
  const _ReasonRow({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: sans(15, weight: selected ? 800 : 600, color: c.ink),
                ),
              ),
              const SizedBox(width: 12),
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? c.danger : Colors.transparent,
                  border: Border.all(
                    color: selected ? c.danger : c.line,
                    width: 2,
                  ),
                ),
                child: selected
                    ? const Icon(
                        Icons.check_rounded,
                        size: 14,
                        color: Colors.white,
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
